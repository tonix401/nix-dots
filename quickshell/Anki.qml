pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Reviews due Anki cards through AnkiConnect (the anki-connect-server on localhost:8765).
// The popup is AnkiPopup.qml; `qs ipc call anki ...` (shell.qml) drives it from outside.
Singleton {
    id: root

    readonly property string url: "http://127.0.0.1:8765"

    property bool open: false
    property bool busy: false
    property bool revealed: false
    property var card: null // { id, deck, question, answer, questionSounds, answerSounds }: HTML without the card's style, images and sound markers; sounds are media file names
    property string mediaDir: ""
    readonly property var sounds: !card ? [] : revealed ? card.answerSounds : card.questionSounds
    property int dueCount: 0
    property string error: ""
    property string deck: "" // the deck to learn from (with its subdecks); "" = all decks
    property var decks: []
    property int graded: 0 // cards answered since the popup opened
    readonly property int freeAfter: 5 // Esc closes the popup after this many cards

    readonly property bool canClose: card === null || graded >= freeAfter

    readonly property bool empty: card === null && error === "" && !busy

    // `callback` gets the result; a failure sets `error` instead.
    function call(action, params, callback) {
        const xhr = new XMLHttpRequest();
        xhr.onreadystatechange = () => {
            if (xhr.readyState !== XMLHttpRequest.DONE)
                return;
            let reply = null;
            try {
                reply = JSON.parse(xhr.responseText);
            } catch (e) {}
            if (!reply || reply.error) {
                root.busy = false;
                root.error = reply?.error ?? "Anki is not reachable on " + root.url;
                return;
            }
            root.error = "";
            callback(reply.result);
        };
        xhr.open("POST", url);
        xhr.setRequestHeader("Content-Type", "application/json");
        xhr.send(JSON.stringify({
            action: action,
            version: 6,
            params: params
        }));
    }

    // Qt's rich text has no <ruby>: it would print the pinyin between the characters. A run of ruby
    // characters (the card's g-word / g-zh span) becomes a two-row table, pinyin above its character.
    function rubyTable(cls, attrs, inner) {
        const size = cls === "g-word" ? 29 : 20;
        const color = attrs.match(/color:\s*([^;"]+)/)?.[1] ?? Theme.on_surface;
        const units = [];
        let bold = false;
        const re = /<ruby>([\s\S]*?)<rt>([\s\S]*?)<\/rt><\/ruby>|<(\/?)b>|(&#?\w+;|[^<])/g;
        let m;
        while ((m = re.exec(inner))) {
            if (m[3] !== undefined)
                bold = m[3] === "";
            else if (m[1] !== undefined)
                units.push({
                    base: m[1],
                    rt: m[2],
                    bold: bold
                });
            else
                units.push({
                    base: m[4],
                    rt: "",
                    bold: bold
                });
        }
        const cell = (text, px, c, b) => '<td align="center"><span style="font-size:' + px + 'px;color:' + c + (b ? ";font-weight:600" : "") + '">' + (text || "&nbsp;") + "</span></td>";
        return '<table cellspacing="0" cellpadding="1"><tr>' + units.map(u => cell(u.rt, 11, Theme.on_surface_variant, false)).join("") + "</tr><tr>" + units.map(u => cell(u.base, size, color, u.bold)).join("") + "</tr></table>";
    }

    // What the card's HTML leaves once its stylesheet, scripts, images and buttons are gone. Sound
    // markers become ▶ links (play:<file>): nothing plays by itself.
    function clean(html, fieldSounds) {
        return html.replace(/<style[\s\S]*?<\/style>|<script[\s\S]*?<\/script>|<!--[\s\S]*?-->|<img[^>]*>|<div id="replay-container">[\s\S]*?<\/div>/gi, "").replace(/<div id="audio"[^>]*>([\s\S]*?)<\/div>/gi, "$1").replace(/<span class="(g-word|g-zh)"([^>]*)>((?:(?!<\/span>)[\s\S])*?<ruby>(?:(?!<\/span>)[\s\S])*?)<\/span>/g, (all, cls, attrs, inner) => root.rubyTable(cls, attrs, inner)).replace(/font-size:\s*([\d.]+)em/g, (all, em) => "font-size:" + Math.round(em * 18) + "px").replace(/\[anki:play:\w+:(\d+)\]|\[sound:([^\]]+)\]/g, (all, n, file) => {
            const f = file ?? fieldSounds[Number(n)];
            return f ? '<a href="play:' + encodeURIComponent(f) + '"><span style="font-size:14px;color:' + Theme.primary + '">▶</span></a>' : "";
        }).trim();
    }

    // The files a side plays. Its [anki:play:q:N] markers number the sounds of the note's fields in
    // order; a plain [sound:file] stays as it is.
    function soundsOf(html, fieldSounds) {
        const out = [];
        const re = /\[anki:play:\w+:(\d+)\]|\[sound:([^\]]+)\]/g;
        let m;
        while ((m = re.exec(html))) {
            const file = m[2] ?? fieldSounds[Number(m[1])];
            if (file)
                out.push(file);
        }
        return out;
    }

    // Plays the given media files one after the other (mpv; a new call replaces the last). Always
    // started by hand: the ▶ links on the card, the header button or R.
    function playFiles(files) {
        player.running = false;
        if (files.length === 0 || !open)
            return;
        if (mediaDir === "") {
            call("getMediaDirPath", {}, dir => {
                root.mediaDir = dir;
                root.playFiles(files);
            });
            return;
        }
        player.command = ["mpv", "--no-video", "--no-terminal", "--force-window=no", ...files.map(f => mediaDir + "/" + f)];
        player.running = true;
    }

    // All the sounds of the current side.
    function play() {
        playFiles(sounds);
    }

    Process {
        id: player
    }

    // Loads the first due card (reviews and learning cards).
    function next() {
        busy = true;
        revealed = false;
        call("findCards", {
            query: deck === "" ? "is:due" : 'is:due deck:"' + deck.replace(/(["\\*_])/g, "\\$1") + '"'
        }, ids => {
            root.dueCount = ids.length;
            if (ids.length === 0) {
                root.card = null;
                root.busy = false;
                return;
            }
            root.call("cardsInfo", {
                cards: [ids[0]]
            }, infos => {
                const info = infos[0];
                const parts = info.answer.split(/<hr id=answer>/i);
                const answer = parts[parts.length - 1]; // the answer side repeats the question above the divider
                const fieldSounds = [];
                for (const f of Object.values(info.fields).sort((a, b) => a.order - b.order)) {
                    const re = /\[sound:([^\]]+)\]/g;
                    let m;
                    while ((m = re.exec(f.value)))
                        fieldSounds.push(m[1]);
                }
                root.card = {
                    id: info.cardId,
                    deck: info.deckName,
                    question: root.clean(info.question, fieldSounds),
                    answer: root.clean(answer, fieldSounds),
                    questionSounds: root.soundsOf(info.question, fieldSounds),
                    answerSounds: root.soundsOf(answer, fieldSounds)
                };
                root.busy = false;
            });
        });
    }

    function reveal() {
        if (card && !revealed) {
            revealed = true;
        }
    }

    // ease: 1 again, 2 hard, 3 good, 4 easy. Returns false when there is nothing to answer.
    function answer(ease) {
        if (!card || !revealed || busy || ease < 1 || ease > 4)
            return false;
        busy = true;
        call("answerCards", {
            answers: [
                {
                    cardId: card.id,
                    ease: ease
                }
            ]
        }, () => {
            root.graded++;
            root.next();
        });
        return true;
    }

    function setDeck(name) {
        deck = name;
        next();
    }

    function show() {
        open = true;
        graded = 0;
        call("deckNames", {}, names => {
            root.decks = names.filter(n => n !== "Default").sort();
        });
        next();
    }

    function hide() {
        open = false;
        player.running = false;
    }

    // The popup blocks the screen while a card is due, so SUPER+A cannot dismiss it until it is free (canClose); `close` still can.
    function toggle() {
        if (!open)
            show();
        else if (canClose)
            hide();
    }
}
