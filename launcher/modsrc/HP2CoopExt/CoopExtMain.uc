//================================================================================
// CoopExtMain - entry of HP2CoopExt.u, our own package. CoopManager (HGame)
// loads it by name and calls the hooks of HGame.CoopExt, which this class
// overrides. Our features move here step by step.
//================================================================================

class CoopExtMain extends CoopExt;

const Version = "1";

var CoopExtHud HudParts;
var CoopExtUnstuck Unstuck;
var CoopExtMenu Menu;
var CoopExtSkip Skip;
var CoopExtRevive Revive;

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

function Init(CoopManager m)
{
    Super.Init(m);
    Unstuck = new class'CoopExtUnstuck';
    Unstuck.Init(m);
    Menu = new class'CoopExtMenu';
    Menu.Init(m, Unstuck);
    Skip = new class'CoopExtSkip';
    Skip.Init(m);
    Revive = new class'CoopExtRevive';
    Revive.Init(m);
}

function Tick(float dt)
{
    Unstuck.Tick(dt);
    Skip.Tick(dt);
}

function LevelReset()
{
    Unstuck.LevelReset();
    Skip.LevelReset();
    Revive.LevelReset();
}

function bool PeerMessage(out string parts[24], int n)
{
    return Unstuck.PeerMessage(parts, n) || Skip.PeerMessage(parts, n) || Revive.PeerMessage(parts, n);
}

function SkipPressed()
{
    Skip.VoteSkip();
}

function MenuTick(FEInGamePage P, float dt)
{
    Menu.Tick(P, dt);
}

function MenuBeforePaint(FEInGamePage P)
{
    Menu.BeforePaint(P);
}

function MenuPaintCount(FEInGamePage P, Canvas C, float fScaleFactor)
{
    Menu.PaintCount(P, C, fScaleFactor);
}

function bool MenuNotify(FEInGamePage P, UWindowDialogControl C, int Kind)
{
    return Menu.Notify(P, C, Kind);
}

function ReviveTick(float dt)
{
    Revive.Tick(dt);
}

function SpellHitPuppet()
{
    Revive.SpellHit();
}

function bool IsReviveCast()
{
    return Revive.IsReviveCast();
}

function bool ShowMessage(string s)
{
    if (HudParts == None)
        HudParts = new class'CoopExtHud';
    HudParts.AddMessage(s, Mgr.Level.TimeSeconds);
    return true;
}

