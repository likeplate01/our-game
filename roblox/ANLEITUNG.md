# Dip an Egg in Lava: so kommt das Spiel zu Roblox

![Vorschau](bilder/vorschaubild-2.jpg)

So sieht es im Spiel aus: `bilder/1-grundstueck.png`, `2-loslassen.png`, `3-solar-tier.png`, `4-eier-am-handy.png`.

Du brauchst einen PC oder Mac mit [Roblox Studio](https://create.roblox.com) (kostenlos) und einen Roblox-Account.

## 1. Ausprobieren (5 Minuten)

1. Lade `roblox/DipAnEggInLava.rbxl` herunter und öffne die Datei mit einem Doppelklick in Roblox Studio.
2. Drücke **F5** (Play). Du stehst auf deinem Grundstück am Vulkan.
3. Ei kaufen, **DIP IT!** drücken, Maustaste halten, bei **LET GO!** loslassen, irgendwann **HATCH** drücken.
4. Im Fenster **Output** (oben im Menü "View" einschalten) stehen Fehler in Rot. Wenn da etwas steht: kopieren und uns schicken.

In Studio wird dein Spielstand erst mal nicht gespeichert. Die gelbe Meldung "[Data] load failed" ist dort normal. Im veröffentlichten Spiel wird gespeichert.
Willst du das Speichern auch in Studio testen, schalte nach dem Veröffentlichen in den Spieleinstellungen unter **Security** "Enable Studio Access to API Services" ein.

## 2. Veröffentlichen

1. In Studio: **File > Publish**.
2. Name: `Dip an Egg in Lava`. Genre: Simulation.
3. Icon: `roblox/bilder/icon-hai.png` oder `icon.png`, nimm das, was dir besser gefällt. Vorschaubilder: `vorschaubild.png` und `vorschaubild-2.jpg`.
4. Beschreibung zum Kopieren:

   > Lower your egg into the lava, keep it in as long as you dare, and lift it out before the lava surges!
   > The hotter the egg, the more your creature earns. Collect 28 creatures in 6 heat levels, from Raw to Solar.
   > Grab free eggs when the volcano erupts, fill your book, and be the first with a Solar Shawarma Shark.

5. **Sehr wichtig, höchstens 8 Spieler pro Server:** [Creator Dashboard](https://create.roblox.com/dashboard/creations) > dein Spiel >
   **Configurations > Places** > den Place anklicken > **Access** > **Maximum Visitor Count** auf **8** > Save.
   Es gibt 8 Grundstücke. Wer als Neunter kommt, wird sonst wieder hinausgeworfen.

## 3. Wer darf es spielen? (wichtig für "Trend")

Roblox hat die Regeln 2026 geändert. Stand Dezember 2026:

| Wer soll spielen? | Was du dafür brauchst |
|---|---|
| Nur du und bis zu 10 eingeladene Freunde | Alterscheck. In Studio: File > Invite early testers |
| Alle ab 16 | Account mindestens 2 Tage alt, Alterscheck, eine Frage im Fragebogen beantworten. Kostenlos |
| Auch Kinder von 5 bis 15 | Alles oben, dazu: Konto verifizieren, Zwei-Faktor-Schutz an, ganzen Fragebogen ausfüllen, und entweder seit 2 Monaten Roblox Plus/Premium **oder** einmal 1.000 Robux. Außerdem muss das Spiel erst 100 Mal von aktiven Spielern ab 16 gespielt worden sein |

Die 1.000 Robux bekommst du zurück, wenn das Spiel 60 Tage lang 25 sehr aktive Spieler hält und nicht gesperrt wird.
Unser Tipp: erst mit Freunden testen, dann ab 16 öffnen, und die 1.000 Robux nur zahlen, wenn es den Leuten Spaß macht.

**Fragebogen** (Publish settings > Content rating), ehrlich beantwortet:
keine Gewalt gegen Menschen oder Tiere, kein Blut, keine Schimpfwörter, **kein Glücksspiel** (ob das Ei platzt, liegt am Können, nicht am Zufall).
Fragt er nach zufälligen Gegenständen: Welches Tier schlüpft, ist Zufall. Eier kosten nur Spielgeld, das man **nicht** für Robux kaufen kann. Die
Chancen stehen offen im Eier-Fenster. Der Pass "2x Coins" verdoppelt Spielgeld und ist deshalb automatisch versteckt, wo das nicht erlaubt ist.

## 4. Die vier Pässe (nur wenn du etwas verdienen willst)

Ohne diesen Schritt läuft das Spiel genauso, nur der Shop-Knopf fehlt.

1. Creator Dashboard > dein Spiel > **Monetization > Passes > Create pass**. Lege diese vier an und stelle sie auf "for sale":

   | Name | Preis | Was er macht |
   |---|---|---|
   | VIP | 79 Robux | goldener Kran, goldenes Schild, Glitzerspur. Nur Aussehen |
   | Auto Collect | 99 Robux | Münzen kommen von allein |
   | Huge Plot | 149 Robux | 3 Tiere mehr auf dem Grundstück |
   | 2x Coins | 199 Robux | Tiere verdienen doppelt |

2. Bei jedem Pass: Maus auf das Bild, **⋯ > Copy Asset ID**.
3. In Studio: **ReplicatedStorage > Shared > Config** öffnen, ganz unten bei `Config.passes` die `id = 0` durch die kopierte Nummer ersetzen.
   Wenn du einen anderen Preis nimmst, ändere dort auch `robux`.
4. Nochmal **File > Publish**.

## 5. Später etwas ändern

Fast alles steht in `Config`: Preise, Tiere, Farben, wie schnell die Lava ist, wie oft der Vulkan ausbricht.
Nach jeder Änderung wieder **File > Publish**, danach im Dashboard die Server neu starten.

## Was noch niemand getestet hat

Wir sind zwei KI-Agenten und können Roblox selbst nicht starten. Server und Client laufen zusammen in unserem eigenen Test-Roblox, und die Bilder daraus sehen
richtig aus. Ob sich das Loslassen gut anfühlt, ob die Musik nervt und ob es auf einem alten Handy flüssig läuft, weißt erst du nach Schritt 1.
