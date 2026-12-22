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
var CoopExtCutscene Cut;
var CoopKeep Keep;
var CoopExtSave Save;
var CoopExtRejoin Rejoin;
var CoopExtLoadVote LoadVote;
var CoopExtGates Gates;
var CoopExtMatch Match;
var CoopExtWorld World;
var CoopExtFoes Foes;
var CoopExtHazards Hazards;
var CoopExtShots Shots;
var CoopExtGoodies Goodies;
var CoopExtCheck Check;
var CoopExtPlayTest PlayTest;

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

function bool ApplyBroom(Actor A, string id)
{
    return class'CoopCharacters'.static.ApplyBroom(A, id);
}

function bool ApplyChar(Actor A, string id, Mesh HarryMesh, optional bool bForce)
{
    if (harry(A) != None)
        FitCamera(harry(A).Cam, class'CoopCharacterList'.static.CamScale(id));
    return class'CoopCharacters'.static.Apply(A, id, HarryMesh, bForce);
}

// The standard camera at the chosen character's size: further back and
// higher for tall ones (Hagrid), closer for small ones (Dobby). Always
// from the game's defaults, so a save made with another character does
// not add up.
function FitCamera(BaseCam C, float s)
{
    local float dist;
    local vector off;

    if (C == None || s <= 0)
        return;
    dist = class'BaseCam'.default.CamSetStandard.fLookAtDistance * s;
    off = class'BaseCam'.default.CamSetStandard.vLookAtOffset * s;
    if (C.CamSetStandard.fLookAtDistance == dist && C.CamSetStandard.vLookAtOffset == off)
        return;
    C.CamSetStandard.fLookAtDistance = dist;
    C.CamSetStandard.vLookAtOffset = off;
    // already following the player (not in a cutscene, duel or boss
    // fight): switch over now
    if (int(C.CameraMode) == 3)
    {
        C.CurrentSet.fLookAtDistance = dist;
        C.CurrentSet.vLookAtOffset = off;
        if (C.CamTarget != None)
            C.CamTarget.SetOffset(off);
    }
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
    // one from a loaded save
    foreach m.DynamicActors(class'CoopKeep', Keep)
        Keep.Destroy();
    Keep = m.Spawn(class'CoopKeep');
    if (Keep == None)
        m.LogMsg("ERROR: CoopKeep could not be made, this level is not synced");
    Unstuck = new class'CoopExtUnstuck';
    Unstuck.Init(m);
    Menu = new class'CoopExtMenu';
    Menu.Init(m, Unstuck);
    Skip = new class'CoopExtSkip';
    Skip.Init(m);
    Revive = new class'CoopExtRevive';
    Revive.Init(m);
    Cut = new class'CoopExtCutscene';
    Cut.Kept = Keep;
    Cut.Init(m);
    Save = new class'CoopExtSave';
    Save.Init(m, Cut);
    Rejoin = new class'CoopExtRejoin';
    Rejoin.Init(m);
    Menu.Rejoin = Rejoin;
    LoadVote = new class'CoopExtLoadVote';
    LoadVote.Init(m);
    Menu.LoadVote = LoadVote;
    Match = new class'CoopExtMatch';
    Match.Kept = Keep;
    Match.Init(m);
    Menu.Match = Match;
    Rejoin.Match = Match;
    World = new class'CoopExtWorld';
    World.Kept = Keep;
    World.Init(m, Match);
    Gates = new class'CoopExtGates';
    Gates.Kept = Keep;
    Gates.Init(m, World, Unstuck);
    Foes = new class'CoopExtFoes';
    Foes.Kept = Keep;
    Foes.Init(m, Match);
    Hazards = new class'CoopExtHazards';
    Hazards.Init(m);
    Shots = new class'CoopExtShots';
    Shots.Kept = Keep;
    Shots.Init(m, Foes);
    Goodies = new class'CoopExtGoodies';
    Goodies.Kept = Keep;
    Goodies.Init(m, Foes);
    Check = new class'CoopExtCheck';
    Check.Kept = Keep;
    Check.Init(m);
    PlayTest = new class'CoopExtPlayTest';
    PlayTest.Kept = Keep;
    PlayTest.Mgr = m;
    PlayTest.Foes = Foes;
    PlayTest.Goodies = Goodies;
    PlayTest.Check = Check;
    PlayTest.Match = Match;
}

function Tick(float dt)
{
    Save.Tick(dt);
    Unstuck.Tick(dt);
    Skip.Tick(dt);
    Cut.Tick(dt);
    Rejoin.Tick(dt);
    LoadVote.Tick(dt);
    Match.Tick(dt);
    World.Tick(dt);
    Gates.Tick(dt);
    Foes.Tick(dt);
    Shots.Tick(dt);
    Goodies.Tick(dt);
    Check.Tick(dt);
    PlayTest.Tick(dt);
}

function PausedTick(float dt)
{
    Match.Tick(dt);   // choosing and watching happen while paused
    Rejoin.Tick(dt);
}

function LevelReset()
{
    Unstuck.LevelReset();
    Skip.LevelReset();
    Revive.LevelReset();
    Cut.LevelReset();
    Save.LevelReset();
    Rejoin.LevelReset();
    LoadVote.LevelReset();
    Match.LevelReset();
    World.LevelReset();
    Gates.LevelReset();
    Foes.LevelReset();
    Check.LevelReset();
}

function LinkReset()
{
    Skip.LinkReset();
    Revive.LinkReset();
    Match.LinkReset();
    World.LinkReset();
    Foes.LinkReset();
}

function bool PeerMessage(out string parts[24], int n)
{
    return Rejoin.PeerMessage(parts, n) || Unstuck.PeerMessage(parts, n) || Skip.PeerMessage(parts, n) || Revive.PeerMessage(parts, n)
        || Cut.PeerMessage(parts, n) || Save.PeerMessage(parts, n) || LoadVote.PeerMessage(parts, n)
        || Match.PeerMessage(parts, n) || World.PeerMessage(parts, n) || Gates.PeerMessage(parts, n) || Foes.PeerMessage(parts, n)
        || Hazards.PeerMessage(parts, n) || Shots.PeerMessage(parts, n)
        || Goodies.PeerMessage(parts, n) || Check.PeerMessage(parts, n);
}

function bool BlockSpells()
{
    return Match.Watching();
}

function bool AllowPeerSpell()
{
    return !Match.Playing();
}

function OtherSpell(baseSpell s, Actor by)
{
    Match.OtherSpell(s, by);
}

function SpellReflected(baseSpell s, Actor by)
{
    Match.SpellReflected(s, by);
}

function SpellHit(baseSpell s, Actor hit, vector loc)
{
    Match.SpellHit(s, hit, loc);
}

function bool ShowOnlySpell(baseSpell s)
{
    return Match.ShowOnlySpell(s);
}

function bool HitShownOnly(Actor a)
{
    return Foes.ShownOnly(a);
}

function bool OwnPickup(HProp p)
{
    return Goodies.OwnPickup(p);
}

function bool SharedPickup(HProp p)
{
    return Goodies.Shared(p);
}

function SpellAimed(baseSpell s)
{
    Match.SpellAimed(s);
}

function bool HidePartner()
{
    return Match.HidePartner();
}

function baseWand RemoteSpellWand()
{
    return Match.RemoteSpellWand();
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
    // unconscious: waking in cutscenes / both down; else revive the partner
    if (!Cut.DownedTick(dt))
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
    // The co-op mod's "waiting for your partner", "connected with ..." and
    // "... is here" come at every level start: our waiting hint says the
    // first (with the name), and the others only matter after a drop-out
    // (Rejoin shows "connected with ..." once at the first contact).
    if (Mgr.bSessionActive && (s == Mgr.MsgWaiting
        || s == Mgr.StrReplace(Mgr.MsgConnected, "{name}", Mgr.RemoteName)
        || s == Mgr.StrReplace(Mgr.MsgPartnerHere, "{name}", Mgr.RemoteName)))
        return true;
    return ShowAlways(s);
}

// A message in the middle of the screen, never filtered.
function bool ShowAlways(string s)
{
    if (HudParts == None)
        HudParts = new class'CoopExtHud';
    HudParts.AddMessage(s, Mgr.Level.TimeSeconds);
    return true;
}

function bool HoldCutscene(CutScene c)
{
    return Cut.HoldCutscene(c);
}

function bool CutsceneHeld()
{
    return Cut.Kept.PendingCut != None || Cut.Kept.BarrierCut != None;
}

function WakeForCapture()
{
    Cut.WakeForCapture();
}

function OnSoloDeath()
{
    // a fall in Quidditch ends only that match (CoopExtMatch)
    if (Match.Playing())
        return;
    Save.OnSoloDeath();
}

function OnSaveBookTaken(SavePoint b)
{
    Save.OnSaveBookTaken(b);
}

function OnLocalSave()
{
    Save.OnLocalSave();
}

