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
var CoopExtSolve Solve;
var CoopExtGates Gates;
var CoopExtMatch Match;
var CoopExtWorld World;
var CoopExtObstacles Obstacles;
var CoopExtCounts Counts;
var CoopExtTimers Timers;
var CoopExtSpawns Spawns;
var CoopExtFoes Foes;
var CoopExtHazards Hazards;
var CoopExtShots Shots;
var CoopExtHeads Heads;
var CoopExtOdds Odds;
var CoopExtGoodies Goodies;
var CoopExtCrowd Crowd;
var CoopExtCheck Check;
var CoopExtPlayTest PlayTest;
var CoopExtSession Session;
var CoopExtProgress Progress;
var CoopExtShop Shop;
var CoopExtBoard Board;
var CoopExtPages Pages;

function string Describe()
{
    return "HP2CoopExt " $ Version;
}

function DrawHud(Canvas Canvas, HPHud Hud)
{
    if (HudParts == None)
        HudParts = new class'CoopExtHud';
    HudParts.Draw(Canvas, Hud, Mgr);
    Shop.Draw(Canvas, Hud);
}

function string SanitizeChar(string id)
{
    return class'CoopCharacters'.static.Sanitize(id);
}

function bool BareLook(Actor A)
{
    return class'CoopCharacters'.static.Bare(A);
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
    // one from a loaded save: it knows which enemies were copies then
    foreach m.DynamicActors(class'CoopKeep', Keep)
    {
        class'CoopExtFoes'.static.Wake(Keep);
        Keep.Destroy();
    }
    Keep = m.Spawn(class'CoopKeep');
    if (Keep == None)
        m.LogMsg("ERROR: CoopKeep could not be made, this level is not synced");
    class'CoopExtLooks'.static.Settle(m);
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
    Solve = new class'CoopExtSolve';
    Solve.Init(m);
    Menu.Solve = Solve;
    Match = new class'CoopExtMatch';
    Match.Kept = Keep;
    Match.Init(m);
    Menu.Match = Match;
    Menu.Save = Save;
    Rejoin.Match = Match;
    World = new class'CoopExtWorld';
    World.Kept = Keep;
    World.Init(m, Match);
    Obstacles = new class'CoopExtObstacles';
    Obstacles.Kept = Keep;
    Obstacles.Init(m, World);
    Counts = new class'CoopExtCounts';
    Counts.Kept = Keep;
    Counts.Init(m, World);
    Timers = new class'CoopExtTimers';
    Timers.Kept = Keep;
    Timers.Init(m, World);
    Gates = new class'CoopExtGates';
    Gates.Kept = Keep;
    Gates.Init(m, World, Unstuck);
    Solve.Kept = Keep;
    Solve.World = World;
    Solve.Counts = Counts;
    Solve.Gates = Gates;
    Foes = new class'CoopExtFoes';
    Foes.Kept = Keep;
    Foes.Init(m, Match);
    Counts.Foes = Foes;
    Spawns = new class'CoopExtSpawns';
    Spawns.Kept = Keep;
    Spawns.Init(m, World, Foes, Cut);
    Foes.Spawns = Spawns;
    Hazards = new class'CoopExtHazards';
    Hazards.Init(m);
    Shots = new class'CoopExtShots';
    Shots.Kept = Keep;
    Shots.Init(m, Foes);
    Heads = new class'CoopExtHeads';
    Heads.Mgr = m;
    Heads.Kept = Keep;
    Heads.Foes = Foes;
    Shots.Heads = Heads;
    Heads.Shots = Shots;
    Odds = new class'CoopExtOdds';
    Odds.Mgr = m;
    Odds.Kept = Keep;
    Odds.Foes = Foes;
    Crowd = new class'CoopExtCrowd';
    Crowd.Kept = Keep;
    Crowd.Init(m);
    Goodies = new class'CoopExtGoodies';
    Goodies.Kept = Keep;
    Goodies.Init(m, Foes);
    Goodies.Match = Match;
    Shop = new class'CoopExtShop';
    Shop.Kept = Keep;
    Shop.Init(m);
    Board = new class'CoopExtBoard';
    Board.Init(m);
    Pages = new class'CoopExtPages';
    Pages.Init(m);
    Progress = new class'CoopExtProgress';
    Progress.Init(m);
    Session = new class'CoopExtSession';
    Session.Cut = Cut;
    Session.Save = Save;
    Session.Match = Match;
    Session.Init(m);
    Save.Session = Session;
    LoadVote.Session = Session;
    Rejoin.Session = Session;
    Rejoin.Progress = Progress;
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
    Session.Tick(dt);
    Progress.Tick(dt);
    Save.Tick(dt);
    Unstuck.Tick(dt);
    Skip.Tick(dt);
    Cut.Tick(dt);
    Rejoin.Tick(dt);
    LoadVote.Tick(dt);
    Solve.Tick(dt);
    Match.Tick(dt);
    World.Tick(dt);
    Obstacles.Tick(dt);
    Counts.Tick(dt);
    Timers.Tick(dt);
    Spawns.Tick(dt);
    Gates.Tick(dt);
    Foes.Tick(dt);
    Shots.Tick(dt);
    Heads.Tick(dt);
    Odds.Tick(dt);
    Goodies.Tick(dt);
    Crowd.Tick(dt);
    Shop.Tick(dt);
    Check.Tick(dt);
    PlayTest.Tick(dt);
}

function PausedTick(float dt)
{
    Session.Tick(dt);
    Progress.AskTick();
    Match.Tick(dt);   // choosing and watching happen while paused
    Rejoin.Tick(dt);
    Cut.PausedTick(dt);
    Gates.PausedTick(dt);
    PlayTest.PausedTick();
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
    Solve.LevelReset();
    Match.LevelReset();
    World.LevelReset();
    Obstacles.LevelReset();
    Counts.LevelReset();
    Timers.LevelReset();
    Spawns.LevelReset();
    Gates.LevelReset();
    Foes.LevelReset();
    Crowd.LevelReset();
    Shop.LevelReset();
    Board.LinkReset();
    Pages.LinkReset();
    Check.LevelReset();
    Session.LevelReset();
}

function LinkReset()
{
    Skip.LinkReset();
    Revive.LinkReset();
    Match.LinkReset();
    Cut.LinkReset();
    World.LinkReset();
    Obstacles.LinkReset();
    Counts.LinkReset();
    Timers.LinkReset();
    Spawns.LinkReset();
    Foes.LinkReset();
    Heads.LinkReset();
    Odds.LinkReset();
    Goodies.LinkReset();
    Shop.LinkReset();
    Board.LinkReset();
    Pages.LinkReset();
    LoadVote.LinkReset();
    Session.LinkReset();
    Progress.LinkReset();
}

function bool PeerMessage(out string parts[24], int n)
{
    return Rejoin.PeerMessage(parts, n) || Session.PeerMessage(parts, n) || Progress.PeerMessage(parts, n) || Unstuck.PeerMessage(parts, n) || Skip.PeerMessage(parts, n) || Revive.PeerMessage(parts, n)
        || Cut.PeerMessage(parts, n) || Save.PeerMessage(parts, n) || LoadVote.PeerMessage(parts, n) || Solve.PeerMessage(parts, n)
        || Match.PeerMessage(parts, n) || World.ThingMessage(parts, n) || World.PeerMessage(parts, n) || Obstacles.PeerMessage(parts, n) || Counts.PeerMessage(parts, n) || Timers.PeerMessage(parts, n) || Spawns.PeerMessage(parts, n) || Gates.PeerMessage(parts, n) || Foes.PeerMessage(parts, n)
        || Hazards.PeerMessage(parts, n) || Shots.PeerMessage(parts, n) || Heads.PeerMessage(parts, n) || Odds.PeerMessage(parts, n)
        || Goodies.PeerMessage(parts, n) || Crowd.PeerMessage(parts, n) || Shop.PeerMessage(parts, n) || Board.PeerMessage(parts, n) || Pages.PeerMessage(parts, n) || Check.PeerMessage(parts, n);
}

function ThingSaid(out string parts[24], int n)
{
    if (!Obstacles.PeerMessage(parts, n))
        Counts.PeerMessage(parts, n);
}

function TookItem(string body)
{
    Goodies.Took(body);
}

function bool FollowSlowly()
{
    return Session.FollowSlowly();
}

function bool MayFollow()
{
    return Session.MayFollow();
}

function bool Babble()
{
    return Match.Babble();
}

function bool BlockSpells()
{
    return Match.Watching();
}

function string FoeName(Actor a)
{
    return Foes.NameOf(a);
}

function Actor FoeNamed(string s)
{
    return Foes.Named(s);
}

// The mouse is needed for a vote: its click is no spell.
function bool MouseTaken()
{
    return Shop.TakesClicks();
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

function bool LateFind(HProp p)
{
    return Goodies.LateFind(p);
}

function int PickKind(HProp p)
{
    return class'CoopExtGoodies'.static.KindOf(p);
}

// Guest: the host has loaded a save or started the map again, we do so in a
// moment. What happens here until then is not of the host's world.
function bool KeepBack(string kind)
{
    return !Mgr.bIsHost && (kind == "PICK" || kind == "GP" || kind == "GX" || kind == "GC" || kind == "LTRIG" || kind == "SAVEBOOK" || kind == "CUTSTART" || kind == "CUTREADY")
        && Session.OldWorld();
}

function bool LevelsOwn(HProp p)
{
    return Goodies.LevelsOwn(p);
}

function PeerTook(HProp p)
{
    Progress.PeerTook(p);
    Cut.PeerCaused(p.Event, p.Location);
    Cut.PeerCaused(p.EventToSendOnPickup, p.Location);
}

function bool PeerSettled()
{
    return Session.PeerSettled();
}

function int PeerJumps()
{
    return Session.PeerJumps;
}

function PeerMoved()
{
    if (Mgr.bIsHost && Mgr.Player != None)
        Session.WatchPeer();
}

function PeerTookSaved(int k, vector loc)
{
    Goodies.PeerTookSaved(k, loc);
}

function bool OldWorld()
{
    return Session.OldWorld();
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

function BoardTick(FEQuidPage P, float dt)
{
    Board.Tick(P, dt);
}

function BoardPaint(FEQuidPage P, Canvas C)
{
    Board.Paint(P, C);
}

function BoardClick(FEQuidPage P, UWindowDialogControl C)
{
    Board.Click(P, C);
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
    return Cut.Kept.BarrierCut != None;
}

function WakeForCapture()
{
    Cut.WakeForCapture();
}

function ChapterStart()
{
    Progress.ChapterStart();
}

function LevelStayed()
{
    Session.LevelStayed();
}

function bool CatchLoad()
{
    return Session.CatchLoad();
}

function bool CatchTravel(string map)
{
    return Session.CatchTravel(map);
}

function bool CatchSave()
{
    return Session.CatchSave();
}

function bool QuickKey(bool bLoad)
{
    if (!Mgr.bSessionActive && !Mgr.bConnected)
        return false;
    if (!bLoad)
        Save.QuickRequest();
    else if (Mgr.bConnected)
        LoadVote.MenuRequest();
    // (the engine may crash if it loads while paused)
    else if (Mgr.Level.Pauser != "")
        Mgr.ShowMsg(LoadVote.MsgLoadBlocked);
    else
        Mgr.Player.ConsoleCommand("LoadGame 0");
    return true;
}

function OnSaveBookTaken(SavePoint b)
{
    Save.OnSaveBookTaken(b);
}

