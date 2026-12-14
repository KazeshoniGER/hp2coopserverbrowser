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
