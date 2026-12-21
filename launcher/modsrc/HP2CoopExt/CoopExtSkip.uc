//================================================================================
// CoopExtSkip - skipping a cutscene together: the skip key votes, the HUD
// shows "{name} wants to skip the cutscene (1/2)" (CoopExtHud); when both
// voted, the host tells both games to skip at the same moment.
//================================================================================

class CoopExtSkip extends Object;

var CoopManager Mgr;
var bool bSkipLocal, bSkipRemote;
var float SkipRemoteAt;
var string SkipRemoteCut;   // the cutscene the partner voted for
var string SkipCut;         // to skip here, as soon as the game can
var float SkipCutAt;
var bool bWasInCutscene;
var string SkipVoteText, SkipHintText;

const SKIP_TRY = 4.0;       // seconds a skip waits for its cutscene

function Init(CoopManager m)
{
    Mgr = m;
    SkipVoteText = Mgr.Text("SkipVoteText");
    SkipHintText = Mgr.Text("SkipHintText");
}

function LevelReset()
{
    bSkipLocal = false;
    bSkipRemote = false;
    SkipRemoteCut = "";
}

function VoteSkip()
{
    // without the partner (not connected, or a cutscene only we watch):
    // skip at once
    if (!Mgr.bConnected || Mgr.RemoteMap != Mgr.MapName()
        || (CoopExtMain(Mgr.Ext) != None && CoopExtMain(Mgr.Ext).Cut.PlayingAlone()))
    {
        DoSkip(CurCut());
        return;
    }
    if (bSkipLocal)
        return;
    bSkipLocal = true;
    Mgr.SendPeer("SKIP|"$CurCut());
    CheckSkip();
}

// Our vote may be lost.
function LinkReset()
{
    if (bSkipLocal)
        Mgr.SendPeer("SKIP|"$CurCut());
}

// The cutscene being watched here: playing and not being skipped already
// (while one is skipped the next of its chain may start). "" between two.
function string CurCut()
{
    local CutScene c;
    local string ff;

    foreach Mgr.AllActors(class'CutScene', c)
        if (c.bPlaying)
        {
            if (!c.bFastForwarding)
                return string(c.Name);
            ff = string(c.Name);
        }
    return ff;
}

function CutScene FindCut(string cutName)
{
    local CutScene c;

    foreach Mgr.AllActors(class'CutScene', c)
        if (string(c.Name) ~= cutName)
            return c;
    return None;
}

// The host decides, so both games skip at the same moment.
function CheckSkip()
{
    local string cur;

    cur = CurCut();
    // both votes for the same cutscene (a vote for an earlier one is old)
    if (Mgr.bIsHost && bSkipLocal && bSkipRemote && cur != ""
        && (SkipRemoteCut == "" || SkipRemoteCut ~= cur))
    {
        Mgr.SendPeer("SKIPGO|"$cur);
        DoSkip(cur);
    }
}

// Skip cutName here. The game refuses a skip while it still skips the
// previous cutscene, and the cutscene may start a moment later than in the
// other game: so the skip is kept and tried until it works (SKIP_TRY).
function DoSkip(string cutName)
{
    bSkipLocal = false;
    bSkipRemote = false;
    SkipRemoteCut = "";
    SkipCut = cutName;
    SkipCutAt = Mgr.Level.TimeSeconds;
    TrySkip();
}

function TrySkip()
{
    local PlayerPawn p;
    local HPConsole con;
    local CutScene c;

    if (SkipCut == "")
        return;
    if (Mgr.Level.TimeSeconds - SkipCutAt > SKIP_TRY)
    {
        SkipCut = "";
        return;
    }
    c = FindCut(SkipCut);
    if (c == None || c.bFastForwarding || (!c.bPlaying && c.nPlayedCount > 0))
    {
        SkipCut = "";   // gone, being skipped, or over
        return;
    }
    p = Mgr.Player;
    if (!c.bPlaying || p == None || p.Player == None)
        return;         // not started here yet
    con = HPConsole(p.Player.Console);
    if (con == None || con.bFastForwarding)
        return;         // the previous one is still being skipped
    SkipCut = "";
    con.StartFastForward();
}

function int SkipVotes()
{
    local int n;
    if (bSkipLocal)
        n++;
    if (bSkipRemote)
        n++;
    return n;
}

// Skip votes belong to one cutscene: cleared when ours ends; a vote from
// the partner that arrives before our cutscene starts waits 20 s.
function Tick(float dt)
{
    TrySkip();
    if (Mgr.InCutscene())
        bWasInCutscene = true;
    else
    {
        if (bWasInCutscene)
            LevelReset();
        bWasInCutscene = false;
        if (bSkipRemote && Mgr.Level.TimeSeconds - SkipRemoteAt > 20)
            bSkipRemote = false;
    }
}

// SKIP / SKIPGO / SKIPALONE from the partner, each with a cutscene name.
// True if it was one of ours.
function bool PeerMessage(out string parts[24], int n)
{
    local string cutName;
    local CutScene c;

    cutName = Left(parts[3], 64);
    if (parts[2] == "SKIP")
    {
        // a cutscene we are past already (or do not have): the partner
        // watches it alone and skips it without our vote
        c = FindCut(cutName);
        if (cutName != "" && (c == None || (!c.bPlaying && c.nPlayedCount > 0)))
        {
            Mgr.SendPeer("SKIPALONE|"$cutName);
            return true;
        }
        bSkipRemote = true;
        SkipRemoteAt = Mgr.Level.TimeSeconds;
        SkipRemoteCut = cutName;
        CheckSkip();
    }
    else if (parts[2] == "SKIPGO")
    {
        if (!Mgr.bIsHost)
            DoSkip(cutName);
    }
    else if (parts[2] == "SKIPALONE")
    {
        if (bSkipLocal && cutName != "")
            DoSkip(cutName);
    }
    else
        return false;
    return true;
}
