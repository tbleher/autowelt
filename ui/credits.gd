class_name Credits
## The credits shown in the menu, in German. CREDITS.md is the full list for the
## repository: keep both in step. Licences such as CC BY require that the game
## names author, source, licence and changes.

const LICENCES: Dictionary[String, String] = {
	"CC BY 3.0": "https://creativecommons.org/licenses/by/3.0/",
	"CC BY 4.0": "https://creativecommons.org/licenses/by/4.0/",
	"CC BY-SA 3.0": "https://creativecommons.org/licenses/by-sa/3.0/",
	"CC BY-SA 4.0": "https://creativecommons.org/licenses/by-sa/4.0/",
	"CC0 1.0": "https://creativecommons.org/publicdomain/zero/1.0/",
	"Public Data License 1.0": "https://www.digital.go.jp/resources/open_data/public_data_license_v1.0",
}

## What, author, source, licence, changes, folder. An entry is left out if its
## folder is not part of this build.
const ENTRIES := [
	["Grand-Prix-Kurs: „Race Circuit with Pit Lane“", "vinish.dev", "https://vinish.dev/free-3d-models/racing-game-worlds/race-circuit-pit-lane", "CC BY 4.0", "Gras auf der Fahrbahn entfernt, 13 Rennwagen und 4 Pylonen weggelassen, Blätter und Büsche durchlässig, unsichtbare Wände am Rand", "res://world/circuit"],
	["Tokio: 3D-Stadtmodell PLATEAU (Takeshiba, 2023)", "Ministerium für Land, Infrastruktur, Verkehr und Tourismus (MLIT), Japan", "https://www.mlit.go.jp/plateau/", "Public Data License 1.0", "Für dieses Spiel umgewandelt und bearbeitet: Straßen auf das Gelände gelegt, Gelände vereinfacht, Meer abgesenkt, Texturen verkleinert", "res://world/tokyo"],
	["Fahrzeuge: Car Kit", "Kenney", "https://kenney.nl/assets/car-kit", "CC0 1.0", "Umgefärbt, Blaulicht ergänzt", "res://car"],
	["Rennstrecke: Racing Kit", "Kenney", "https://kenney.nl/assets/racing-kit", "CC0 1.0", "Größe und Farben angepasst", "res://world/race_track"],
	["Kleinstadt: City Kit Roads, Suburban und Commercial", "Kenney", "https://kenney.nl/assets/city-kit-roads", "CC0 1.0", "Größe und Farben angepasst", "res://world/town"],
	["Großstadt: Downtown City MegaKit", "Quaternius", "https://quaternius.com/packs/downtowncitymegakit.html", "CC0 1.0", "Texturen verkleinert, Fensterglas weggelassen", "res://world/megacity"],
	["Tiere: Ultimate Animated Animal Pack", "Quaternius", "https://quaternius.com/packs/ultimateanimatedanimals.html", "CC0 1.0", "Unbenutzte Animationen entfernt, Oberflächen matt", "res://nature/animals"],
	["Eisbär: aus dem Wolf des Ultimate Animated Animal Pack", "Quaternius", "https://quaternius.com/packs/ultimateanimatedanimals.html", "CC0 1.0", "Umgeformt und umgefärbt, neue Ohren und neuer Schwanz, Angriff ergänzt", "res://nature/animals"],
	["Einhorn: Unicorn", "Polyfork", "https://polyfork.dev/asset/unicorn-base", "CC BY 4.0", "Weiterer Schritt beim Rennen, mattes, leicht leuchtendes Fell", "res://nature/animals"],
	["Steinbock: Alpine ibex", "Polyfork", "https://polyfork.dev/asset/alpine-ibex-base", "CC BY 4.0", "Farben kräftiger, Fressen und Schlafen ergänzt, weiterer Schritt, Oberflächen matt", "res://nature/animals"],
	["Elefant, Giraffe, Zebra, Löwe und Krokodil", "Polyfork", "https://polyfork.dev/asset/elephant-base", "CC BY 4.0", "Fressen, Angriff und Schlafen ergänzt, weiterer Schritt beim Rennen, Oberflächen matt", "res://world/savanna"],
	["Afrikanischer Büffel: aus dem Wasserbüffel", "Polyfork", "https://polyfork.dev/asset/water-buffalo-base", "CC BY 4.0", "Umgefärbt, Hörner umgeformt, Fressen, Angriff und Schlafen ergänzt, weiterer Schritt, Oberflächen matt", "res://world/savanna"],
	["Brachiosaurus, Ankylosaurus und Pteranodon", "Polyfork", "https://polyfork.dev/kit/prehistoric-valley-8638dc", "CC BY 4.0", "Farben kräftiger, Fressen, Schwanzschlag und Gleitflug ergänzt, weiterer Schritt, Oberflächen matt", "res://world/savanna"],
	["Pegasus: Winged Horse", "Polyfork", "https://polyfork.dev/asset/winged-horse-337975", "CC BY 4.0", "Fell wärmer, Mähne, Hufe und Flügelspitzen golden, Grasen und Gleiten ergänzt, Oberflächen matt", "res://world/savanna"],
	["Babydrache: Red fire dragonling", "Polyfork", "https://polyfork.dev/asset/red-fire-dragonling-base", "CC BY 4.0", "Farben kräftiger, Niesen und Schlafen ergänzt, schnellere und weitere Schritte, Oberflächen matt", "res://world/savanna"],
	["Dinosauriernest, schlüpfendes Ei, Rippen, Schädel und Geysir", "Polyfork", "https://polyfork.dev/kit/prehistoric-valley-8638dc", "CC BY 4.0", "Farben kräftiger, Wirbelsäule angehoben, damit Autos hindurchpassen", "res://world/savanna"],
	["Dinosaurier: Animated Dinosaur Pack", "Quaternius", "https://quaternius.com/packs/animateddinosaurs.html", "CC0 1.0", "Unbenutzte Animationen entfernt, Oberflächen matt", "res://nature/animals"],
	["Schaf und Schwein: LowPoly Animated Animals", "Quaternius", "https://quaternius.itch.io/lowpoly-animated-animals", "CC0 1.0", "Gehen, Galopp oder Trab und Grasen ergänzt, Oberflächen matt", "res://nature/animals"],
	["Bodentexturen", "ambientCG", "https://ambientcg.com", "CC0 1.0", "Für Terrain3D zusammengefasst, Erde und Eis umgefärbt", "res://world/textures"],
	["Böden der Dino-Savanne", "Poly Haven", "https://polyhaven.com/textures", "CC0 1.0", "Zusammengepackt für Terrain3D", "res://world/savanna"],
	["Tunnel: Stein- und Betontexturen von Poly Haven", "Rob Tuytel, Dario Barresi, Charlotte Baglioni", "https://polyhaven.com/a/castle_wall_slates", "CC0 1.0", "Umgewandelt und verkleinert", "res://world/tunnel"],
	["Motorgeräusch: „car engine revving up to 7000 rpm (Rover 216 GSi)“", "Tomlija (Matt), aufgenommen von Nata", "https://freesound.org/people/Tomlija/sounds/106553/", "CC BY 3.0", "In Schleifen mit fester Drehzahl geschnitten, Lautstärke angeglichen", "res://car/engine"],
	["Kuh und Stier: „Boerlaedje vatches“", "Lucyin", "https://commons.wikimedia.org/wiki/File:Boerlaedje_vatches.ogg", "CC BY-SA 4.0", "Geschnitten, Lautstärke angeglichen", "res://nature/animals"],
	["Fuchs: „Bellender Fuchs“", "Jugrü", "https://commons.wikimedia.org/wiki/File:Bellender_Fuchs.ogg", "CC BY-SA 3.0", "Geschnitten, Lautstärke angeglichen", "res://nature/animals"],
	["Hirsch: „Hirsch röhrt“", "Jugrü", "https://commons.wikimedia.org/wiki/File:Hirsch_roehrt.ogg", "CC BY-SA 3.0", "Geschnitten, Lautstärke angeglichen", "res://nature/animals"],
	["Elefant: „Elephant voice – trumpeting“", "தகவலுழவன்", "https://commons.wikimedia.org/wiki/File:Elephant_voice_-_trumpeting.ogg", "CC0 1.0", "Geschnitten, Lautstärke angeglichen", "res://world/savanna"],
	["Pferd: „Wiehern“", "Hü.", "https://commons.wikimedia.org/wiki/File:Wiehern.ogg", "Gemeinfrei", "Geschnitten, Lautstärke angeglichen", "res://nature/animals"],
	["Pferd: Aufnahmen S2 und S3 aus PLOS ONE (2015)", "Lemasson A, Remeuf K, Trabalon M, Cuir F, Hausberger M", "https://doi.org/10.1371/journal.pone.0118468", "CC BY 4.0", "Geschnitten, Lautstärke angeglichen", "res://nature/animals"],
	["Esel", "felix.blume", "https://freesound.org/people/felix.blume/sounds/157763/", "CC0 1.0", "Geschnitten, Lautstärke angeglichen", "res://nature/animals"],
	["Wolf: „Wolf howls“", "U.S. Fish and Wildlife Service", "https://commons.wikimedia.org/wiki/File:Wolf_howls.ogg", "Gemeinfrei", "Geschnitten, Lautstärke angeglichen", "res://nature/animals"],
	["Eisbär: „Grizzly Bears Roar“ (Yellowstone-Nationalpark)", "NPS & MSU Acoustic Atlas / Jennifer Jerrett", "https://commons.wikimedia.org/wiki/File:Yellowstone_sound_library_-_Grizzly_Bears_Roar_-_001.mp3", "Gemeinfrei", "Geschnitten, Lautstärke angeglichen", "res://nature/animals"],
	["Hund: „Dog barking“", "Brandon Morris, eingestellt von HaelDB", "https://opengameart.org/content/dog-barking-mono", "CC0 1.0", "Geschnitten, Lautstärke angeglichen", "res://nature/animals"],
	["Schaf: „Sheep bleat“", "Eviatar Bach", "https://commons.wikimedia.org/wiki/File:Sheep_bleat.ogg", "CC0 1.0", "Lautstärke angeglichen, ausgeblendet", "res://nature/animals"],
]

const TERRAIN_COPYRIGHT := "Copyright (c) 2023-2026 Cory Petkovsek, Roope Palmroos, and Contributors."


static func get_bbcode() -> String:
	var parts: PackedStringArray = ["Autowelt verwendet Werke anderer, die sie frei zur Verfügung stellen. Vielen Dank!"]
	for entry: Array in ENTRIES:
		if not DirAccess.dir_exists_absolute(entry[5]):
			continue
		var licence: String = entry[3]
		if LICENCES.has(licence):
			licence = "[url=%s]%s[/url]" % [LICENCES[licence], licence]
		parts.append("[b]%s[/b]\n%s · [url=%s]Quelle[/url] · %s\n[color=#b8c0c8]Geändert: %s[/color]" % [
				entry[0], entry[1], entry[2], licence, entry[4]])
	parts.append("[b]Spiel-Engine: Godot[/b]\nJuan Linietsky, Ariel Manzur und Mitwirkende · "
			+ "[url=https://godotengine.org]Quelle[/url] · MIT-Lizenz (unten)\n"
			+ "[color=#b8c0c8]Geändert: Ladeseite der Browser-Fassung[/color]")
	parts.append("[b]Gelände: Terrain3D[/b]\nCory Petkovsek, Roope Palmroos und Mitwirkende · "
			+ "[url=https://github.com/TokisanGames/Terrain3D]Quelle[/url] · MIT-Lizenz (unten)\n"
			+ "[color=#b8c0c8]Geändert: kleinere Fassung des Gelände-Shaders[/color]")
	# Licence texts are legal texts and stay in their language.
	parts.append("[b]Lizenztext von Godot und Terrain3D[/b]\n[font_size=15]%s\n\n%s[/font_size]" % [
			TERRAIN_COPYRIGHT, Engine.get_license_text()])
	var components: PackedStringArray = []
	for component: Dictionary in Engine.get_copyright_info():
		var licences: PackedStringArray = []
		for part: Dictionary in component.parts:
			if not licences.has(part.license):
				licences.append(part.license)
		components.append("%s (%s)" % [component.name, ", ".join(licences)])
	parts.append("[b]In Godot enthaltene Software[/b]\n[font_size=15]%s[/font_size]\n" % ", ".join(components)
			+ "[url=https://godotengine.org/license/]Näheres bei Godot[/url]")
	return "\n\n".join(parts)
