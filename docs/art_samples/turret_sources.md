# Island defenses

The editable source for each tower is its Godot scene in
`runtime/frontend/models/buildings/crossbow` or `runtime/frontend/models/buildings/cannon`.
Both use newly authored primitive geometry and solid materials defined inside
the scenes. Neither tower uses a downloaded turret mesh, rig, animation clip,
or palette texture.

The arm pivots, string endpoints, winch, loading arc and recoil are driven by
the model scripts. The shared base maps local Z to world up. The weapon points
along local negative Y at zero pitch. The projectile props still use the
existing arrow and cannonball scenes. ItemStack displays the actual magazine.

The three defense screenshots use a temporary test layout with five rounds
per tower. The close-ups show the ready and loading poses.

## Scope of the asset check

No license was located for the previous tower downloads. Do not distribute
the retired originals or assume that older Git revisions and renders have
been cleared. Other asset folders still contain copies of the old palette,
including the sawmill, mine, crafting workshop, log and stone folders.
This record only covers the replacement tower geometry and animation.
