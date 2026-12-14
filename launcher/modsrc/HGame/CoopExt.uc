//================================================================================
// CoopExt - the docking point for our own package HP2CoopExt.u.
//
// Our features live in HP2CoopExt.u (class HP2CoopExt.CoopExtMain extends this
// class). HGame only knows this empty base: Unreal 1 does not allow two
// packages to depend on each other, so HGame calls these functions and the
// extension overrides them. If HP2CoopExt.u is missing or broken, the base
// does nothing and the game plays like the plain co-op mod.
//================================================================================

class CoopExt extends Object;

var CoopManager Mgr;

function Init(CoopManager m)
{
    Mgr = m;
}

// Name and version of the extension, for the log.
function string Describe()
{
    return "";
}

// HUD hook (CoopHud.PostRender, after the game's own HUD).
function DrawHud(Canvas Canvas, HPHud Hud);
