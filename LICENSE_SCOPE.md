# Provisional license scope

This file defines the current license boundary while Kadoka Quest is being
reorganized.

The intended final model is simple:

- reusable Engine: MIT License;
- Developer Tools: MIT License;
- Kadoka Quest game and Kadoka Quest-specific content: Kadoka Quest
  Non-Commercial Game License.

Because reusable engine code and Kadoka Quest-specific implementation are not
yet completely separated, this file is intentionally conservative. A path is
not treated as MIT merely because its name suggests that it may eventually
belong to the engine.

## 1. Currently MIT-licensed Developer Tools

The following paths are licensed under the MIT License in
`LICENSES/MIT.txt`:

- `tools/**`
- `developer_launcher.py`
- `block_editor.py`
- `data_creator.py`
- `map_editor.py`
- `monster_editor.py`
- `run_developer.bat`
- `build_developer.bat`
- `src/kadoka_quest/developer/**`
- `src/kadoka_quest/devtools/**`
- `src/kadoka_quest/apps/developer_launcher.py`
- `src/kadoka_quest/apps/block_editor.py`
- `src/kadoka_quest/apps/data_creator.py`
- `src/kadoka_quest/apps/map_editor.py`
- `src/kadoka_quest/apps/monster_editor.py`
- `src/kadoka_quest/data/developer_monster_creator.py`
- `src/kadoka_quest/data/species_creator.py`
- `src/kadoka_quest/ui/pixel_editor.py`
- `src/kadoka_quest/ui/pixel_operations.py`

These components may be used commercially under the MIT License.

## 2. Reusable Engine target

Reusable engine/runtime code is intended to be MIT-licensed so that third
parties can freely create and commercially sell their own games with it.

At present, engine code is still mixed with Kadoka Quest-specific code.
Therefore, no additional mixed directory is automatically classified as MIT in
this provisional scope.

In particular, the existence of directories such as
`src/kadoka_quest/core/**`, `application/**`, or shared UI/data/runtime code
does not by itself make every file in those directories MIT-licensed.

As separation proceeds, reusable engine files should be moved into a clearly
identified engine component and added to the MIT scope. The intended final
engine component should carry its own MIT license notice.

## 3. Kadoka Quest game and content

Unless a more specific license notice applies, paths not identified as MIT
above are provisionally governed by `LICENSES/KADOKA-GAME.txt`.

This conservative default exists only because physical separation is unfinished.

Kadoka Quest-specific protected content is non-commercial for third parties.
This includes, where applicable:

- Kadoka Quest characters and character designs;
- Kadoka Quest artwork and sprites;
- Kadoka Quest maps and world content;
- Kadoka Quest story, dialogue, and setting;
- Kadoka Quest-specific audio;
- Kadoka Quest branding; and
- other original content specifically created for Kadoka Quest.

## 4. Commercial games built with the Engine/Tools

The Kadoka Quest non-commercial restriction does not prevent commercial use of
MIT-licensed Engine or Developer Tool components.

A third party may create and sell a game using those MIT components, even when
its mechanics, systems, architecture, formats, or workflows closely resemble
Kadoka Quest.

For commercial distribution, Kadoka Quest-specific protected content governed
by `LICENSES/KADOKA-GAME.txt` must not be used unless separate commercial
permission exists.

The commercial game's protected content should therefore be independently
created, separately licensed, public domain, or otherwise lawfully usable.

## 5. Tools do not change content licenses

Loading, editing, exporting, copying, converting, embedding, or packaging
Kadoka Quest-specific material with an MIT-licensed tool or engine component
does not make that material MIT-licensed or commercially usable.

Modifying the MIT-licensed tools does not expand the license of Kadoka
Quest-specific material.

## 6. New files during the transition

A newly added file is not automatically MIT-licensed merely because it is
Python code, reusable-looking code, or useful during development.

When its role is clear, either:

- place it in a clearly MIT-licensed Engine/Developer Tool component;
- add it explicitly to this scope; or
- place a more specific license notice in its directory.

This avoids accidentally releasing Kadoka Quest-specific content under MIT
before separation is complete.

## 7. Third-party material

Third-party license notices always remain applicable to the material they
cover. This scope file cannot grant rights that the Kadoka Quest project does
not own.

## 8. Planned final structure

After physical separation, the target is:

- Engine: MIT License
- Developer Tools / editors: MIT License
- Kadoka Quest game/content: Kadoka Quest Non-Commercial Game License

At that point, component-local license files should replace most of this
path-by-path provisional list, and the top-level LICENSE can remain a short
license index.
