"""Unreal runs this by itself when the editor opens the project.
It makes the game's materials the first time, once the asset list has loaded."""
import unreal

import tf_materials

_handle = None


def _when_ready(_delta):
    if unreal.AssetRegistryHelpers.get_asset_registry().is_loading_assets():
        return
    unreal.unregister_slate_post_tick_callback(_handle)
    tf_materials.build_missing()


# The package command has no editor window to wait for; it runs tf_materials.py directly.
if not unreal.SystemLibrary.is_unattended():
    _handle = unreal.register_slate_post_tick_callback(_when_ready)
