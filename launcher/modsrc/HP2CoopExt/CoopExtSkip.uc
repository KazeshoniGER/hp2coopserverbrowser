//================================================================================
// CoopExtSkip - skipping a cutscene together: the skip key votes, the HUD
// shows "{name} wants to skip the cutscene (1/2)" (CoopExtHud); when both
// voted, the host tells both games to skip at the same moment.
//================================================================================

class CoopExtSkip extends Object;

var CoopManager Mgr;
var bool bSkipLocal, bSkipRemote;
var float SkipRemoteAt;
var bool bWasInCutscene;
var string SkipVoteText, SkipHintText;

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
}

function VoteSkip()
{
    // without the partner (not connected, or a cutscene only we watch):
    // skip at once
    if (!Mgr.bConnected || Mgr.RemoteMap != Mgr.MapName()
        || (CoopExtMain(Mgr.Ext) != None && CoopExtMain(Mgr.Ext).Cut.PlayingAlone()))
    {
        DoSkip();
        return;
    }
    if (bSkipLocal)
        return;
    bSkipLocal = true;
    Mgr.SendPeer("SKIP");
    CheckSkip();
}

// The host decides, so both games skip at the same moment.
function CheckSkip()
{
    if (Mgr.bIsHost && bSkipLocal && bSkipRemote && Mgr.InCutscene())
    {
        Mgr.SendPeer("SKIPGO");
        DoSkip();
    }
}

function DoSkip()
{
    local PlayerPawn p;

    bSkipLocal = false;
    bSkipRemote = false;
    p = Mgr.Player;
    if (Mgr.InCutscene() && p.Player != None && HPConsole(p.Player.Console) != None)
        HPConsole(p.Player.Console).StartFastForward();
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

// SKIP / SKIPGO from the partner (no fields). True if it was one of ours.
function bool PeerMessage(out string parts[24], int n)
{
    if (parts[2] == "SKIP")
    {
        bSkipRemote = true;
        SkipRemoteAt = Mgr.Level.TimeSeconds;
        CheckSkip();
    }
    else if (parts[2] == "SKIPGO")
    {
        if (!Mgr.bIsHost)
            DoSkip();
    }
    else
        return false;
    return true;
}
