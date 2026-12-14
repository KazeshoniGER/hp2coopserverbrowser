//================================================================================
// CoopExtMain - entry of HP2CoopExt.u, our own package. CoopManager (HGame)
// loads it by name and calls the hooks of HGame.CoopExt, which this class
// overrides. Our features move here step by step.
//================================================================================

class CoopExtMain extends CoopExt;

const Version = "1";

var CoopExtHud HudParts;

function string Describe()
{
    return "HP2CoopExt " $ Version;
}

function DrawHud(Canvas Canvas, HPHud Hud)
{
    if (HudParts == None)
        HudParts = new class'CoopExtHud';
    HudParts.Draw(Canvas, Hud, Mgr);
}

function string SanitizeChar(string id)
{
    return class'CoopCharacters'.static.Sanitize(id);
}

function bool ApplyChar(Actor A, string id, Mesh HarryMesh, optional bool bForce)
{
    return class'CoopCharacters'.static.Apply(A, id, HarryMesh, bForce);
}

function Animation AnimsFor(Mesh M)
{
    return class'CoopCharacters'.static.AnimsFor(M);
}

function float WandScale(string id)
{
    return class'CoopCharacterList'.static.WandScale(id);
}

function float VoicePitch(string id)
{
    return class'CoopCharacterList'.static.VoicePitch(id);
}

