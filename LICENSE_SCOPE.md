# Provisional license scope

This file defines the current license boundary while Kadoka Quest is being
reorganized.

The current licensing model is:

- reusable Engine: currently Apache License 2.0;
- Developer Tools: currently Apache License 2.0;
- Kadoka Quest game and Kadoka Quest-specific content: Kadoka Quest Personal
  Evaluation License.

Apache License 2.0 is the current license for the Engine and Developer Tools,
not a promise that every future version will use Apache License 2.0. Future
versions may use a different, additional, or dual license.

Because reusable engine code and Kadoka Quest-specific implementation are not
yet completely separated, this file is intentionally conservative.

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

These components may be used commercially and redistributed subject to Apache
License 2.0.

## 2. Reusable Engine target

Reusable engine/runtime code separated in the current version is intended to
be Apache-2.0-licensed so third parties can create and commercially sell their
own games with it under the terms applicable to that version.

This describes the current licensing policy only. The license for future
versions of the Engine may change.

At present, engine code is still mixed with Kadoka Quest-specific code.
Therefore, no additional mixed directory is automatically classified as
Apache-2.0.

Directories such as `src/kadoka_quest/core/**`, `application/**`, or shared
UI/data/runtime code are not automatically Apache-2.0 merely because they may
contain reusable code.

As separation proceeds, reusable engine files should be moved into a clearly
identified engine component and added to the Apache-2.0 scope.

## 3. Kadoka Quest game and content

Unless a more specific license notice applies, paths not identified as
Apache-2.0 above are provisionally governed by
`LICENSES/KADOKA-GAME.txt`.

Kadoka Quest is currently treated substantially as a preview/prototype. The
default permission for material governed by the game license is private,
personal experience and evaluation.

Redistribution of that material requires prior permission from the copyright
holder regardless of whether the redistribution is:

- commercial or non-commercial;
- paid or free;
- modified or unmodified; or
- a complete copy or a redistribution of Kadoka Quest-specific protected
  portions.

Commercial use also requires separate explicit permission.

## 4. Games built with the Engine/Tools

The Kadoka Quest Personal Evaluation License does not restrict rights granted
under Apache License 2.0 for Engine or Developer Tool components.

A third party may create and sell a game using those Apache-2.0 components,
even when its mechanics, systems, architecture, formats, or workflows closely
resemble Kadoka Quest.

Kadoka Quest-specific protected content governed by
`LICENSES/KADOKA-GAME.txt` cannot be carried into such a distribution without
the required permission.

## 5. Tools do not change content licenses

Loading, editing, exporting, copying, converting, embedding, or packaging
Kadoka Quest-specific material with an Apache-2.0 tool or engine component does
not make that material Apache-2.0 or freely redistributable.

## 6. License changes across versions

Licenses are evaluated for the particular version, release, commit, file, or
component being used.

The copyright holder may apply different licenses, additional licenses, or
dual-licensing terms to future versions or newly distributed material.

A future license change does not by itself revoke or retroactively replace a
license already granted for a previously distributed copy. Users who update to
or copy material from a later version must check the terms applicable to that
later material.

## 7. New files during the transition

A newly added file is not automatically Apache-2.0 merely because it is Python
code, reusable-looking code, or useful during development.

When its role is clear, place it in a clearly Apache-2.0 Engine or Developer
Tool component, add it explicitly to this scope, or give it a more specific
license notice.

## 8. Third-party material

Third-party license notices always remain applicable to the material they
cover. This scope file cannot grant rights that the Kadoka Quest project does
not own.

## 9. Planned final structure

After physical separation, the current target is:

- Engine: Apache License 2.0 for the versions released under that license
- Developer Tools / editors: Apache License 2.0 for the versions released under
  that license
- Kadoka Quest game/content: Kadoka Quest Personal Evaluation License

This target does not guarantee Apache License 2.0 for future Engine or Developer
Tool versions.

At that point, component-local license files should replace most of this
path-by-path provisional list.
