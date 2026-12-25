//================================================================================
// CoopExtTalk - the small talks of the story: a few seconds, up to five
// lines, or just a look at a door that opens; no save, no new chapter ("Look,
// a bridge!"). Nobody waits for them, and nobody is held by them: both games
// play the scene at the same moment beside the players. The figures speak and
// walk and the doors open, but the lines for Harry go to the stand-ins
// (CoopStandIn) and the camera stays. Two kinds are played as they are: a short
// look (both see it, BothLook), and one that sends its player back (SendsBack).
//================================================================================

class CoopExtTalk extends Object;

const MATE = "CoopMate";      // the names of the stand-ins in the scripts
const LENS = "CoopLens";
const LINES_MAX = 5;
const SLEEP_MAX = 8.0;        // waits in its longest thread
const QUICK_MAX = 15.0;       // ... if it is only a look at something (QuickCut)
const END_MAX = 4.0;          // the one beside us, skipped, is over by then
const AGAIN_AFTER = 30.0;     // one that can come again: played for the partner this often

var CoopManager Mgr;
var CoopExtCutscene Cut;
var name Again[16];           // what was played for the partner last, and when
var float AgainAt[16];
var int AgainNext;
var float EndingAt;           // when we began to end the scene beside us, 0: we do not
var string Whole[20];         // the scene's own scripts while its reduced ones are read

function Init(CoopManager m, CoopExtCutscene c)
{
    Mgr = m;
    Cut = c;
}

function LevelReset()
{
    local int i;

    for (i = 0; i < ArrayCount(Again); i++)
        Again[i] = '';
    Cut.Kept.OwnTalk = None;
    Cut.Kept.SideTalk = None;
    Cut.Kept.NextTalk = None;
    EndingAt = 0;
    Cut.Kept.Mate = None;
    Cut.Kept.Lens = None;
    FindStandIns();
}

// (those of a loaded save)
function FindStandIns()
{
    local CoopStandIn s;

    foreach Mgr.AllActors(class'CoopStandIn', s)
    {
        s.Mgr = Mgr;
        if (s.CutName == MATE)
            Cut.Kept.Mate = s;
        else
            Cut.Kept.Lens = s;
    }
}

// A save made while the partner's small talk played beside us: it plays on in
// the loaded game, and is still theirs, not ours to watch or to skip.
function FindAside(CoopStandIn s)
{
    local CutScript t;

    if (s != None && Cut.Kept.SideTalk == None)
        t = CutScript(s.CutNotifyActor);
    if (t != None && t.parentCutScene != None && t.parentCutScene.bPlaying && t.parentCutScene != Cut.Kept.OwnTalk)
        Cut.Kept.SideTalk = t.parentCutScene;
}

// A short scene has our own Harry or our view: skipped without a vote.
function bool InTalk()
{
    return Cut.Kept.OwnTalk != None && Cut.Kept.OwnTalk.bPlaying;
}

// c starts for us: our own small talk, if it is one.
function OwnStart(CutScene c)
{
    if (Cut.Kept.SideTalk == c)
        Cut.Kept.SideTalk = None;
    if (Mgr.bConnected && Cut.SmallTalk(c))
        Cut.Kept.OwnTalk = c;
}

// c, a small one of ours, starts now.
function Begin(CutScene c)
{
    if (Cut.QuickCut(c) || Cut.SoftCut(c) || SendsBack(c))
    {
        OwnStart(c);
        Cut.PlayCutNow(c);
    }
    else
        PlayAside(c, true);
}

// c only shows something, and once: both see it. (Not who lies unconscious: a
// scene that takes the view would wake them. One that can come again would let
// the partner take our view as often as they like.)
function bool BothLook(CutScene c)
{
    return c.bPlayOnce && Cut.QuickCut(c) && !Mgr.bDowned;
}

// c puts its player back to where they came from (caught by somebody).
function bool SendsBack(CutScene c)
{
    local int i;
    local string s, l, w;

    for (i = 0; i < ArrayCount(c.aThreadScripts); i++)
    {
        s = c.aThreadScripts[i];
        while (NextLine(s, l))
        {
            w = Cut.Word(l, l);
            if ((w ~= "Harry" || w ~= Mgr.Player.CutName) && Cut.Word(l, l) ~= "Teleport")
                return true;
        }
    }
    return false;
}

// A small talk still plays beside us.
function bool Aside()
{
    local CutScene c;

    c = Cut.Kept.SideTalk;
    return c != None && (c.bPlaying || c.IsInState('Running'));
}

// A scene of ours comes: the one beside us ends first (it is done quickly,
// not cut off), or the figures both use would be missing in ours.
function EndAside()
{
    if (!Aside() || EndingAt != 0)
        return;
    EndingAt = Mgr.Level.TimeSeconds;
    Cut.Kept.SideTalk.FastForward();
}

// True: c waits until the scene beside us has ended (Tick starts it).
function bool WaitsForAside(CutScene c)
{
    if (Cut.Kept.NextTalk == c)
        return true;
    if (!Aside() || Cut.Kept.NextTalk != None || c == Cut.Kept.SideTalk)
        return false;
    EndAside();
    Cut.Kept.NextTalk = c;
    return true;
}

// Every frame.
function Tick()
{
    local CutScene c;

    FindAside(Cut.Kept.Mate);
    FindAside(Cut.Kept.Lens);
    // (one that cannot be skipped plays to its end, but not for ever)
    if (Aside() && !(EndingAt != 0 && Mgr.Level.TimeSeconds - EndingAt > END_MAX))
    {
        // (it began a moment ago: only a running one can be skipped)
        if (EndingAt != 0 && !Cut.Kept.SideTalk.bFastForwarding && Cut.Kept.SideTalk.bPlaying)
            Cut.Kept.SideTalk.FastForward();
    }
    else
    {
        EndingAt = 0;
        Cut.Kept.SideTalk = None;
        c = Cut.Kept.NextTalk;
        // (another one waits already: after it)
        if (c != None && (Cut.Kept.BarrierCut == None || Cut.Kept.DeferredCut == None))
        {
            Cut.Kept.NextTalk = None;
            if (Cut.Kept.BarrierCut != None)
                Cut.Defer(c);   // (a big one came meanwhile)
            else
                Begin(c);
        }
    }
    if (Cut.Kept.OwnTalk != None && !Cut.Kept.OwnTalk.bPlaying && !Cut.Kept.OwnTalk.IsInState('Running'))
        Cut.Kept.OwnTalk = None;
}

// Can c be played as a small talk: only what we know how to do without
// Harry, and nothing that moves the story on (a lesson, a map change, a save,
// the next big scene).
function bool Small(CutScene c)
{
    local int i, talk;
    local float sleep, longest, most;
    local string fired;
    local bool bQuick;

    if (c.bLevelLoadStarts || c.FileName != "" || c.UncompiledFileName != "" || Mgr.Player == None)
        return false;
    bQuick = Cut.QuickCut(c);
    fired = "|";
    for (i = 0; i < ArrayCount(c.aThreadScripts); i++)
    {
        sleep = 0;
        if (c.aThreadScripts[i] != "" && !SmallLines(c, c.aThreadScripts[i], bQuick, talk, sleep, fired))
            return false;
        longest = FMax(longest, sleep);
    }
    most = SLEEP_MAX;
    if (bQuick)
        most = QUICK_MAX;
    return talk <= LINES_MAX && longest <= most && !Cut.LeadsOut(c) && !StartsMore(c, fired);
}

function bool SmallLines(CutScene c, string s, bool bQuick, out int talk, out float sleep, out string fired)
{
    local string l, w1, w2, me;

    s = Caps(s);
    me = Caps(Mgr.Player.CutName);
    while (NextLine(s, l))
    {
        w1 = Cut.Word(l, l);
        w2 = Cut.Word(l, l);
        if (In(w1, "|IF|IFNOT|ELSE|GOTO|SETMACRO|PLAYMACRO|SAVEGAME|LOADSAVE|SAVENUM|LOADNUM|CHANGEGAMESTATE|CONSOLECOMMAND|FORCEFINISH|")
            || In(w1, "|SETOBJECTIVEID|SETCUTQUESTIONACTOR|AGGRESSIVECAPTURES|SETVARIABLE|{|}|")
            || Left(w1, 3) == "IF(" || Left(w1, 6) == "WHILE(" || Left(w1, 1) == "{" || w2 == "CHANGEGAMESTATE")
            return false;
        if (w1 == "SLOMO")
        {
            if (!bQuick)
                return false;
        }
        else if (w1 == me || w1 == "HARRY")
        {
            // (one that can come again and again only sends its player back)
            if (!In(w2, "|WALKTO|RUNTO|TURNTO|SAY|TALK|M212SAY|ADDHPOINTSG|ANIMATE|FACIALANIMSON|FACIALANIMSOFF|PLAYFACIALANIM|FACE|")
                && (c.bPlayOnce || w2 != "TELEPORT"))
                return false;
        }
        else if (w1 == "BASECAM")
        {
            if (!bQuick && !In(w2, "|FLYTO|TARGET|TELEPORT|LOCKED|FLASH|SHAKE|FOV|") && (c.bPlayOnce || !In(w2, "|FADEIN|FADEOUT|")))
                return false;
        }
        else if (w1 == "SLEEP")
            sleep += float(w2);
        else if (w1 == "TRIGGER" && w2 != "")
            fired = fired$w2$"|";
        if (w2 == "SAY" || w2 == "TALK" || w2 == "M212SAY")
            talk++;
    }
    return true;
}

function bool In(string w, string list)
{
    return w != "" && InStr(list, "|"$w$"|") >= 0;
}

// c was played for the partner a moment ago.
function bool JustPlayed(CutScene c)
{
    local int i;

    for (i = 0; i < ArrayCount(Again); i++)
        if (Again[i] == c.Name && AgainAt[i] > 0 && Mgr.Level.TimeSeconds - AgainAt[i] < AGAIN_AFTER)
            return true;
    return false;
}

// It starts a lesson, a duel, a boss fight or another scene that is for both.
function bool StartsMore(CutScene c, string fired)
{
    local Actor a;
    local CutScene o;

    if (fired == "|")
        return false;
    foreach Mgr.AllActors(class'Actor', a)
    {
        if (a == c || a.Tag == '' || !In(Caps(string(a.Tag)), fired))
            continue;
        o = CutScene(a);
        if (o == None)
        {
            if (InStr(Caps(string(a.Class.Name)), "LESSON") >= 0 || InStr(Caps(string(a.Class.Name)), "DUEL") >= 0
                || a.IsA('BossEncounterTrigger') || a.IsA('WhompingWillow'))
                return true;
        }
        else if (o.bTriggerStarts && !Cut.QuickCut(o) && !Cut.SoftCut(o))
            return true;
    }
    return false;
}

// The event ev does something to the player of the game it is fired in: a
// menu, a hint, music, a fade. (A hint that is only switched on or off by it
// goes on or off in both games.)
function bool Personal(string ev)
{
    local Actor a;

    if (ev == "")
        return false;
    foreach Mgr.AllActors(class'Actor', a)
        if (string(a.Tag) ~= ev && CutScene(a) == None && Left(string(a.GetStateName()), 12) != "OtherTrigger"
            && (a.IsA('QuidditchKiosk') || class'CoopExtWorld'.static.LocalOnly(a)))
            return true;
    return false;
}

// The next line of s that says something, without its comment.
function bool NextLine(out string s, out string l)
{
    local int i, j;

    while (s != "")
    {
        i = InStr(s, Chr(10));
        if (i < 0)
        {
            l = s;
            s = "";
        }
        else
        {
            l = Left(s, i);
            s = Mid(s, i + 1);
        }
        j = InStr(l, ";");
        if (j >= 0)
            l = Left(l, j);
        j = InStr(l, "/");
        if (j >= 0)
            l = Left(l, j);
        l = Cut.Trimmed(l);
        if (l != "")
            return true;
    }
    return false;
}

// Play c here without taking us. bOurs: we walked into it, not the partner.
function PlayAside(CutScene c, bool bOurs)
{
    local int i;

    Cut.Kept.Mate = StandIn(MATE, bOurs);
    Cut.Kept.Lens = StandIn(LENS, bOurs);
    for (i = 0; i < ArrayCount(Whole); i++)
    {
        Whole[i] = c.aThreadScripts[i];
        if (Whole[i] != "")
            c.aThreadScripts[i] = Reduced(Whole[i], bOurs);
    }
    if (!bOurs)
    {
        Again[AgainNext] = c.Name;
        AgainAt[AgainNext] = Mgr.Level.TimeSeconds;
        AgainNext = (AgainNext + 1) % ArrayCount(Again);
    }
    if (Cut.Kept.OwnTalk == c)
        Cut.Kept.OwnTalk = None;
    Cut.Kept.SideTalk = c;
    Cut.PlayCutNow(c);   // (reads the scripts at once)
    for (i = 0; i < ArrayCount(Whole); i++)
    {
        c.aThreadScripts[i] = Whole[i];
        Whole[i] = "";
    }
}

function CoopStandIn StandIn(string cutName, bool bOurs)
{
    local CoopStandIn s;

    // (one from a save is as good)
    foreach Mgr.AllActors(class'CoopStandIn', s)
        if (s.CutName == cutName)
            break;
    if (s == None || s.CutName != cutName)
        s = Mgr.Spawn(class'CoopStandIn', , , Mgr.RLoc);
    if (s == None)
        return None;
    s.CutName = cutName;
    s.bOurs = bOurs;
    s.Mgr = Mgr;
    s.Forget();
    s.Follow();
    return s;
}

// The script with the stand-ins for Harry and the camera, without what holds
// a player, and without what is for who walked into it alone (menus, hints). Whom a figure leads
// somewhere stays our own Harry: it waits for the one it leads long after.
function string Reduced(string s, bool bOurs)
{
    local string l, w, me, o, r, t;
    local bool bLead;

    me = Mgr.Player.CutName;
    while (NextLine(s, l))
    {
        if (Left(l, 18) ~= "DisablePlayerInput" || Left(l, 17) ~= "EnablePlayerInput")
            continue;
        t = l;
        if (Cut.Word(t, t) ~= "Slomo")
            continue;
        t = l;
        if (!bOurs && Cut.Word(t, t) ~= "Trigger" && Personal(Cut.Word(t, t)))
            continue;
        o = "";
        bLead = InStr(Caps(l), " LEADACTOR ") >= 0;
        while (l != "")
        {
            w = Cut.Word(l, l);
            if (w ~= "BaseCam")
                w = LENS;
            else if (!bLead && (w ~= me || w ~= "Harry"))
                w = MATE;
            if (w != "")
                o = o$w$" ";
        }
        r = r$Left(o, Len(o) - 1)$Chr(10);
    }
    return r;
}
