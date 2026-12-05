# Neue 3D-Objekte: Gemini → Tripo → Welt

Kostenlos. Die Tripo-Website gibt etwa 13 Modelle pro Monat gratis. Gratis-Modelle sind dort öffentlich sichtbar und nur privat nutzbar.

## Ablauf
1. **Gemini:** Einen Prompt von unten einfügen und ein Bild erzeugen lassen. Wenn das Objekt abgeschnitten ist, einen Schatten wirft oder mehrere Objekte zeigt, einfach neu erzeugen lassen.
2. Das Bild speichern (PNG oder JPG).
3. **Tripo** (tripo3d.ai, einloggen): „Image to 3D“ wählen, das Bild hochladen und erzeugen lassen.
   - Wenn es angeboten wird, **„Smart Mesh“ / Low Poly** einschalten. Das spart Rechenleistung in der Brille.
   - Texturen: Standard reicht. „Detailed“ sieht man in der PSVR1 kaum.
4. Das Modell als **GLB** herunterladen.
5. Die Datei **umbenennen**. Der Dateiname wird der Name, mit dem du das Objekt per Sprache bestellst, z. B. `pferd.glb`, `windmuehle.glb`. Nur Kleinbuchstaben, keine Leerzeichen.
6. Die Datei nach **`~/psvr-kino/welt/modelle/eingang/`** legen.
7. Mir Bescheid sagen. Ich verkleinere das Modell für die Brille (höchstens 4000 Dreiecke) und starte die App neu. Danach kannst du sagen: „Stell ein Pferd neben den Brunnen.“

## Gemini-Prompts
Alle Prompts nutzen dieselben Regeln, damit Tripo sie gut umsetzen kann: ein einzelnes Objekt, ganz im Bild, 3/4-Ansicht von leicht oben, weißer Hintergrund, weiches gleichmäßiges Licht, kein Schlagschatten, kein Boden und ein klarer, leicht stilisierter Look mit matten Farben, passend zur Welt.

Gemeinsamer Schluss (steht schon in jedem Prompt):
`single object, fully visible, centered, three-quarter view from slightly above, plain pure white background, soft even studio lighting, no cast shadow, no ground, no text, stylized clean shapes, matte colors, game asset concept, high detail silhouette`

**Pferd**
> A friendly brown horse with dark mane standing calmly on all four legs, single object, fully visible, centered, three-quarter view from slightly above, plain pure white background, soft even studio lighting, no cast shadow, no ground, no text, stylized clean shapes, matte colors, game asset concept, high detail silhouette

**Hund**
> A cute golden retriever dog sitting upright, looking forward, single object, fully visible, centered, three-quarter view from slightly above, plain pure white background, soft even studio lighting, no cast shadow, no ground, no text, stylized clean shapes, matte colors, game asset concept, high detail silhouette

**Katze**
> A sitting orange tabby cat with tail wrapped around its paws, single object, fully visible, centered, three-quarter view from slightly above, plain pure white background, soft even studio lighting, no cast shadow, no ground, no text, stylized clean shapes, matte colors, game asset concept, high detail silhouette

**Reh**
> A standing deer with small antlers, alert pose, single object, fully visible, centered, three-quarter view from slightly above, plain pure white background, soft even studio lighting, no cast shadow, no ground, no text, stylized clean shapes, matte colors, game asset concept, high detail silhouette

**Windmühle**
> A traditional Dutch windmill with wooden sails and a stone base, single object, fully visible, centered, three-quarter view from slightly above, plain pure white background, soft even studio lighting, no cast shadow, no ground, no text, stylized clean shapes, matte colors, game asset concept, high detail silhouette

**Statue**
> A classical marble statue of a thinker on a square pedestal, single object, fully visible, centered, three-quarter view from slightly above, plain pure white background, soft even studio lighting, no cast shadow, no ground, no text, stylized clean shapes, matte colors, game asset concept, high detail silhouette

**Auto**
> A small retro city car in light blue with round headlights, single object, fully visible, centered, three-quarter view from slightly above, plain pure white background, soft even studio lighting, no cast shadow, no ground, no text, stylized clean shapes, matte colors, game asset concept, high detail silhouette

**Ruderboot**
> A wooden rowing boat with two oars resting inside, single object, fully visible, centered, three-quarter view from slightly above, plain pure white background, soft even studio lighting, no cast shadow, no ground, no text, stylized clean shapes, matte colors, game asset concept, high detail silhouette

**Drache**
> A friendly green dragon standing on its hind legs with folded wings, single object, fully visible, centered, three-quarter view from slightly above, plain pure white background, soft even studio lighting, no cast shadow, no ground, no text, stylized clean shapes, matte colors, game asset concept, high detail silhouette

**Eigenes Objekt:** Den ersten Teil ersetzen („A …“) und den gemeinsamen Schluss dranhängen.

## Ehrlich gesagt
- Tiere und Figuren werden von Tripo meist gut. Dünne Teile wie Windmühlenflügel, Ruder oder Beine können krumm oder verschmolzen herauskommen.
- Die Objekte behalten ihre Farben aus dem Bild. Claude kann sie nicht umfärben.
- Pro Welt höchstens etwa 15 dieser Modelle, sonst wird es in Stereo ruckelig.
