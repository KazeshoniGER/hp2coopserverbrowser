//================================================================================
// CoopExtRevive - reviving the unconscious partner: holding a spell locked
// on the lying partner charges the revive (REVIVE_TIME); released when full,
// the spell revives. The unconscious state itself (falling, lying, getting
// up, waking in cutscenes, both down) stays in HGame (CoopManager,
// CoopHarry, CoopPuppet). Texts for the HUD (CoopExtHud).
//================================================================================

class CoopExtRevive extends Object;

const REVIVE_TIME = 4.0;      // seconds you must hold a spell on the partner
const HIDDEN_FOR = 0.3;       // our figure hidden this long without a reason is shown

var CoopManager Mgr;
var float ReviveCharge;       // how long we have held a spell on the partner
var float ReviveSeenAt;
var bool bReviveCharged;      // fully charged: the next spell that hits revives
var bool bReviveSent;
var float HiddenSince;        // 0: seen, or hidden for a reason
var string DownSelfText, DownPartnerText, ReviveText, MsgRevivedYou, MsgYouRevived;
var string DownSelfWaitText, DownPartnerWaitText, ReviveReadyText;

function Init(CoopManager m)
{
    Mgr = m;
    DownSelfText = Mgr.Text("DownSelfText");
    DownPartnerText = Mgr.Text("DownPartnerText");
    ReviveText = Mgr.Text("ReviveText");
    MsgRevivedYou = Mgr.Text("MsgRevivedYou");
    MsgYouRevived = Mgr.Text("MsgYouRevived");
    DownSelfWaitText = Mgr.Text("DownSelfWaitText");
    DownPartnerWaitText = Mgr.Text("DownPartnerWaitText");
    ReviveReadyText = Mgr.Text("ReviveReadyText");
    LevelReset();
}

function LevelReset()
{
    ReviveCharge = 0;
    bReviveCharged = false;
    bReviveSent = false;
}

function Tick(float dt)
{
    local harry p;

    ShowSelf();
    if (!Mgr.bRemoteDowned)
    {
        LevelReset();
        return;
    }
    if (bReviveSent)
    {
        // until the partner reports being up again; still down after a while
        // (fell again at once, or it was lost): can be revived again
        if (Mgr.Level.TimeSeconds - ReviveSeenAt > 3.0)
            LevelReset();
        return;
    }
    // Holding a spell locked on the unconscious partner charges the revive;
    // released when full, the spell flies and revives when it hits
    // (CoopPuppet.Touch -> SpellHit).
    p = Mgr.Player;
    if (Mgr.bAllowRevive && p != None && Mgr.Puppet != None && p.SpellCursor != None
        && p.SpellCursor.aCurrentTarget == Mgr.Puppet)
    {
        // aiming again after losing the target: charge from 0 again
        if (Mgr.Level.TimeSeconds - ReviveSeenAt > 0.3)
        {
            bReviveCharged = false;
            ReviveCharge = 0;
        }
        ReviveCharge = FMin(ReviveCharge + dt, REVIVE_TIME);
        ReviveSeenAt = Mgr.Level.TimeSeconds;
        if (ReviveCharge >= REVIVE_TIME)
            bReviveCharged = true;
    }
    else if (bReviveCharged)
    {
        // released: give the spell time to fly
        if (Mgr.Level.TimeSeconds - ReviveSeenAt > 3.0)
        {
            bReviveCharged = false;
            ReviveCharge = 0;
        }
    }
    else if (Mgr.Level.TimeSeconds - ReviveSeenAt > 0.3)
        ReviveCharge = 0;
}

// The abyss hides our figure (harry.TakeDamage). On its feet or unconscious
// it is seen again, whatever hid it and whenever.
function ShowSelf()
{
    local CoopExtMatch m;

    m = CoopExtMain(Mgr.Ext).Match;
    if (Mgr.Player == None || !Mgr.Player.bHidden || Mgr.InCutscene() || (m != None && m.Watching())
        || (!Mgr.bDowned && (Mgr.MyHudHealth(false) <= 0 || !(Mgr.Player.IsInState('PlayerWalking') || Mgr.Player.IsInState('stateCoopGettingUp')))))
    {
        HiddenSince = 0;
        return;
    }
    if (HiddenSince == 0 || HiddenSince > Mgr.Level.TimeSeconds)
        HiddenSince = Mgr.Level.TimeSeconds;
    if (Mgr.Level.TimeSeconds - HiddenSince < HIDDEN_FOR)
        return;
    HiddenSince = 0;
    Mgr.Player.CoopShowAgain();
    Mgr.LogMsg("figure shown again ("$Mgr.Player.GetStateName()$", unconscious "$Mgr.bDowned$")");
}

function LinkReset()
{
    if (bReviveSent)
        Mgr.SendPeer("REVIVE");
}

// A spell touched the unconscious partner.
function SpellHit()
{
    if (!bReviveCharged || bReviveSent || !Mgr.bRemoteDowned)
        return;
    bReviveCharged = false;
    ReviveCharge = 0;
    bReviveSent = true;
    ReviveSeenAt = Mgr.Level.TimeSeconds;
    Mgr.SendPeer("REVIVE");
    Mgr.LogMsg("revived "$Mgr.RemoteName);
    Mgr.ShowMsg(MsgYouRevived, Mgr.RemoteName);
}

function bool IsReviveCast()
{
    local harry p;

    p = Mgr.Player;
    return Mgr.bRemoteDowned && Mgr.Puppet != None && p != None && p.SpellCursor != None
        && p.SpellCursor.aCurrentTarget == Mgr.Puppet;
}

// REVIVE from the partner (no fields): only means something while we are
// unconscious and reviving is on.
function bool PeerMessage(out string parts[24], int n)
{
    if (parts[2] != "REVIVE")
        return false;
    if (Mgr.bDowned && Mgr.bAllowRevive && Mgr.Player != None)
    {
        Mgr.bDowned = false;
        Mgr.Player.CoopRevive(Mgr.ReviveHealth());
        Mgr.LogMsg("revived by "$Mgr.RemoteName$" (health "$Mgr.MyHudHealth(false)$"/"$Mgr.MyHudHealth(true)$")");
        Mgr.ShowMsg(MsgRevivedYou, Mgr.RemoteName);
    }
    return true;
}

// Still aiming at the unconscious partner (for the HUD).
function bool IsReviveAiming()
{
    return Mgr.Level.TimeSeconds - ReviveSeenAt < 0.2;
}

function int RevivePercent()
{
    return Clamp(int(ReviveCharge * 100.0 / REVIVE_TIME), 0, 100);
}
