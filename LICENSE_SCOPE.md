# Provisional license scope

This file defines the current license boundary while Kadoka Quest is being
reorganized.

The intended final model is:

- reusable Engine: Apache License 2.0;
- Developer Tools: Apache License 2.0;
- Kadoka Quest game and Kadoka Quest-specific content: Kadoka Quest
  Non-Commercial Game License.

Because reusable engine code and Kadoka Quest-specific implementation are not
yet completely separated, this file is intentionally conservative. A path is
not treated as Apache-2.0 merely because its name suggests that it may
eventually belong to the engine.

## 1. Currently Apache-2.0-licensed Developer Tools

The following paths are licensed under the Apache License, Version 2.0 in
`LICENSES/Apache-2.0.txt`:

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

These components may be used commercially subject to Apache License 2.0.

## 2. Reusable Engine target

Reusable engine/runtime code is intended to be Apache-2.0-licensed so that
third parties can create and commercially sell their own games with it while
retaining clear copyright, attribution, modification-notice, and patent terms.

At present, engine code is still mixed with Kadoka Quest-specific code.
Therefore, no additional mixed directory is automatically classified as
Apache-2.0 in this provisional scope.

In particular, directories such as `src/kadoka_quest/core/**`,
`application/**`, or shared UI/data/runtime code are not automatically
Apache-2.0 merely because they may contain reusable code.

As separation proceeds, reusable engine files should be moved into a clearly
identified engine component and added to the Apache-2.0 scope.

## 3. Kadoka Quest game and content

Unless a more specific license notice applies, paths not identified as
Apache-2.0 above are provisionally governed by
`LICENSES/KADOKA-GAME.txt`.

Kadoka Quest-specific protected content is non-commercial for third parties,
including where applicable its characters, character designs, artwork, sprites,
maps, world content, story, dialogue, setting, audio, branding, and other
original Kadoka Quest content.

## 4. Commercial games built with the Engine/Tools

The Kadoka Quest non-commercial restriction does not prevent commercial use of
Apache-2.0 Engine or Developer Tool components.

A third party may create and sell a game using those components, even when its
mechanics, systems, architecture, formats, or workflows closely resemble
Kadoka Quest.

For commercial distribution, Kadoka Quest-specific protected content governed
by `LICENSES/KADOKA-GAME.txt` must not be used unless separate commercial
permission exists.

## 5. Tools do not change content licenses

Loading, editing, exporting, copying, converting, embedding, or packaging
Kadoka Quest-specific material with an Apache-2.0 tool or engine component does
not make that material Apache-2.0 or commercially usable.

Modifying the Apache-2.0 tools does not expand the license of Kadoka
Quest-specific material.

## 6. License changes across versions

Licenses are evaluated for the particular version, release, commit, file, or
component being used.

The copyright holder may apply different licenses, additional licenses, or
dual-licensing terms to future versions or newly distributed material.

A future license change does not by itself revoke or retroactively replace a
license already granted for a previously distributed copy. Material received
under Apache License 2.0 remains subject to that Apache-2.0 grant for that
copy, even if a later version is distributed under different terms.

Users who update to or copy material from a later version must check and comply
with the license notices applicable to that later material.

## 7. New files during the transition

A newly added file is not automatically Apache-2.0 merely because it is Python
code, reusable-looking code, or useful during development.

When its role is clear, either place it in a clearly Apache-2.0 Engine or
Developer Tool component, add it explicitly to this scope, or give it a more
specific license notice.

## 8. Third-party material

Third-party license notices always remain applicable to the material they
cover. This scope file cannot grant rights that the Kadoka Quest project does
not own.

## 9. Planned final structure

After physical separation, the target is:

- Engine: Apache License 2.0
- Developer Tools / editors: Apache License 2.0
- Kadoka Quest game/content: Kadoka Quest Non-Commercial Game License

At that point, component-local license files should replace most of this
path-by-path provisional list.
