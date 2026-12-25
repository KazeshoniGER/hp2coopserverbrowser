//================================================================================
// CoopExtOdds - small things that each game would decide alone.
//
// PD|pad            a Spongify pad was switched on by a spell. The same spell
//                   flies here, too; if it missed, the pad goes on after GRACE.
// VN|seller|count   how much bark or mucus a seller has left: the host's
//                   number (each game rolls its own). From the guest: what it
//                   has left after a sale, -1 asks for the host's number.
// SG|level          Goyle's sleep was disturbed (a pig, a player too near).
//================================================================================

class CoopExtOdds extends Object;

const SCAN_EVERY = 0.2;
const GRACE = 1.0;
const PAD_REACH = 4096.0;
const SELL_REACH = 1000.0;
const WAKE_REACH = 1500.0;    // (a pig they chased; fully awake he makes the game load its last save)
const MOST_STOCK = 99;
const MOST_SOLD = 3;          // sold to the guest at once
const WAKE_EVERY = 1.5;
const RATE = 5.0;
const BURST = 20.0;

var CoopManager Mgr;
var CoopKeep Kept;
var CoopExtFoes Foes;
var LevelInfo ForLevel;
var string PName[64];
var byte bOn[64];
var byte bTheirs[64];         // on because the partner's is: said by them, not by us
var float WantAt[64];
var int NumPads;
var string VName[16];
var int Stock[16];            // last said or heard; -1: to be said
var int NumSellers;
var int Slept, WantLevel;     // Goyle: how awake he was at the last look; as awake as in the partner's game
var float ScanAt, WakeAt;
var float Tokens, TokensAt;

function LinkReset()
{
    local int i;

    for (i = 0; i < NumSellers; i++)
        Stock[i] = -1;
}

function Build()
{
    local SpongifyPad p;
    local Characters c;

    ForLevel = Mgr.Level;
    NumPads = 0;
    NumSellers = 0;
    ScanAt = 0;
    WakeAt = 0;
    WantLevel = 0;
    Tokens = BURST;
    TokensAt = 0;
    Kept.Goyle = None;
    foreach Mgr.AllActors(class'SpongifyPad', p)
        if (NumPads < ArrayCount(PName))
        {
            Kept.Pads[NumPads] = p;
            PName[NumPads] = string(p.Name);
            bOn[NumPads] = byte(p.IsEnabled());
            bTheirs[NumPads] = 0;
            WantAt[NumPads] = 0;
            NumPads++;
        }
    foreach Mgr.AllActors(class'Characters', c)
    {
        if (SleepingGoyle(c) != None)
        {
            Kept.Goyle = SleepingGoyle(c);
            Slept = Kept.Goyle.WakeLevel;
        }
        else if ((c.CharacterSells == Sells_WBark || c.CharacterSells == Sells_FMucus) && NumSellers < ArrayCount(VName))
        {
            Kept.Sellers[NumSellers] = c;
            VName[NumSellers] = string(c.Name);
            Stock[NumSellers] = -1;
            NumSellers++;
        }
    }
}

function Tick(float dt)
{
    local int i;

    if (Mgr.Player == None)
        return;
    if (ForLevel != Mgr.Level)
        Build();
    if (Mgr.Level.TimeSeconds < ScanAt)
        return;
    ScanAt = Mgr.Level.TimeSeconds + SCAN_EVERY;
    for (i = 0; i < NumPads; i++)
        if (Kept.Pads[i] != None)
            Pad(i, Kept.Pads[i]);
    for (i = 0; i < NumSellers; i++)
        if (Kept.Sellers[i] != None)
            Seller(i, Kept.Sellers[i]);
    if (Kept.Goyle != None)
        Sleeper(Kept.Goyle);
}

function Pad(int i, SpongifyPad p)
{
    local byte now;

    if (WantAt[i] != 0 && Mgr.Level.TimeSeconds > WantAt[i])
    {
        WantAt[i] = 0;
        if (p.IsInState('stateDisabled'))
        {
            bTheirs[i] = 1;
            p.HandleSpellSpongify();
        }
    }
    now = byte(p.IsEnabled());
    if (now == bOn[i])
        return;
    bOn[i] = now;
    if (now == 0)
        bTheirs[i] = 0;
    else if (bTheirs[i] == 0 && Foes.bPartnerHere)
        Mgr.SendPeer("PD|"$PName[i]);
}

function Seller(int i, Characters c)
{
    if (!Foes.bPartnerHere)
    {
        Stock[i] = -1;
        return;
    }
    if (c.nCurrIngrCount == Stock[i])
        return;
    // (more than before: rolled anew, the host's number counts)
    if (Mgr.bIsHost)
        Mgr.SendPeer("VN|"$VName[i]$"|"$c.nCurrIngrCount);
    // (what we bought, not what is left: the host may have bought as well)
    else if (c.nCurrIngrCount < Stock[i])
        Mgr.SendPeer("VN|"$VName[i]$"|"$(Stock[i] - c.nCurrIngrCount));
    else
        Mgr.SendPeer("VN|"$VName[i]$"|-1");
    Stock[i] = c.nCurrIngrCount;
}

function Sleeper(SleepingGoyle g)
{
    if (!Foes.bPartnerHere)
        Slept = 0;              // (told when they are back)
    else if (g.WakeLevel > Slept)
    {
        Slept = g.WakeLevel;
        if (Slept > WantLevel)
            Mgr.SendPeer("SG|"$Slept);
    }
    if (WantLevel <= g.WakeLevel || Mgr.Level.TimeSeconds < WakeAt || !g.IsInState('stateSleep'))
        return;
    WakeAt = Mgr.Level.TimeSeconds + WAKE_EVERY;
    g.PigWakeGoyle();           // (one level; not while our player takes the hair)
}

function bool PeerMessage(out string parts[24], int n)
{
    local int i, k;

    if (parts[2] != "PD" && parts[2] != "VN" && parts[2] != "SG")
        return false;
    if (n < 4 || Mgr.Player == None || ForLevel != Mgr.Level || !Foes.PartnerHere())
        return true;
    Tokens = FMin(BURST, Tokens + (Mgr.Level.TimeSeconds - TokensAt) * RATE);
    TokensAt = Mgr.Level.TimeSeconds;
    if (Tokens < 1)
        return true;
    Tokens -= 1;
    if (parts[2] == "SG")
    {
        if (Kept.Goyle != None && (!Mgr.bIsHost || CoopExtMain(Mgr.Ext).World.GuestNear(Kept.Goyle.Location, WAKE_REACH)))
            WantLevel = Max(WantLevel, Clamp(int(parts[3]), 0, 4));
        return true;
    }
    if (parts[2] == "PD")
    {
        for (i = 0; i < NumPads; i++)
            if (PName[i] == parts[3])
                break;
        if (i < NumPads && Kept.Pads[i] != None && WantAt[i] == 0
            && (!Mgr.bIsHost || CoopExtMain(Mgr.Ext).World.GuestNear(Kept.Pads[i].Location, PAD_REACH)))
            WantAt[i] = Mgr.Level.TimeSeconds + GRACE;
        return true;
    }
    for (i = 0; i < NumSellers; i++)
        if (VName[i] == parts[3])
            break;
    if (n < 5 || i == NumSellers || Kept.Sellers[i] == None)
        return true;
    k = Clamp(int(parts[4]), -1, MOST_STOCK);
    if (!Mgr.bIsHost)
    {
        if (k < 0)
            return true;
        Seller(i, Kept.Sellers[i]);     // (bought this moment: told first)
        Kept.Sellers[i].nCurrIngrCount = k;
        Stock[i] = k;
        return true;
    }
    if (k > 0 && CoopExtMain(Mgr.Ext).World.GuestNear(Kept.Sellers[i].Location, SELL_REACH))
        Kept.Sellers[i].nCurrIngrCount = Max(0, Kept.Sellers[i].nCurrIngrCount - Min(k, MOST_SOLD));
    Stock[i] = -1;              // the guest hears our number
    return true;
}

defaultproperties
{
}
