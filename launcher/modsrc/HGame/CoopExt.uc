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

// ---- characters (HP2CoopExt.CoopCharacters) ---------------------------------
// Without the extension everyone plays Harry.

// A character id from the launcher or the partner, made safe ("HARRY" if
// unknown).
function string SanitizeChar(string id)
{
    return "HARRY";
}

// Put the character's model on A. True if the model changed.
function bool ApplyChar(Actor A, string id, Mesh HarryMesh, optional bool bForce)
{
    return false;
}

// The animation set for a model.
function Animation AnimsFor(Mesh M)
{
    return Animation(DynamicLoadObject("HPModels.skHarryAnims", class'Animation'));
}

// Wand size and voice pitch for a character (1 = Harry's).
function float WandScale(string id)
{
    return 1.0;
}

function float VoicePitch(string id)
{
    return 1.0;
}

