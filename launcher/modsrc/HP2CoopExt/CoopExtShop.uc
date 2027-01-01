//================================================================================
// CoopExtShop - buying is for both. While one player talks to a seller, the
// other hears the same lines and sees the same bar with the thing and its
// price, the beans going down, and what was bought. Who stands near has a
// vote: agree with a click, as in the game. Two votes against each other are a
// tie, and then the host's counts, so the host's click settles it at once and
// the guest's waits for the host's for a moment.
// A duel with a student is one for both and takes both to another map: it needs
// the host's yes, wherever the host is on the map, and then nobody has to agree
// a second time on the way (CoopExtSession.Agree). The host's own yes to one
// waits until the guest has seen the offer and answered, or their time is up.
// What a seller calls out without a sale (nothing left to sell; "come here!")
// is for both as well.
//
// SH|map|sub|...    from the buyer (the sale runs in the buyer's game):
//   T|seller|line               a line is said (LINE_...)
//   O|seller|round|price        an offer: the bar is up
//   P|round|pick                the buyer's own vote
//   S|seller|price              sold
//   E                           the sale is over
//   L|seller|line               called out, no sale (LINE_OUT, LINE_LURE)
//                   from the other one:
//   V|round|pick                VOTE_... : theirs, or that they (do not) choose
// Both show each other's mouse at the bar: BM (CoopExtPages), in units of it.
//================================================================================

class CoopExtShop extends Object;

const VOTE_NONE = 0;          // does not vote
const VOTE_YES = 1;
const VOTE_NO = 2;
const VOTE_THINKS = 3;        // sees the buttons, no answer yet

const LINE_HARRY = 1;
const LINE_SELL = 2;
const LINE_HOWTO = 3;
const LINE_OUT = 8;
const LINE_LAST = 8;
const LINE_LURE = 9;

const AT_SELLER = 600.0;      // where the partner stands who buys
const NEAR = 1500.0;          // who is no farther from the seller has a vote
const VOTE_TIME = 10.0;       // ... for so long: the buttons take the mouse
const DUEL_TIME = 15.0;       // ... for a duel
const DUEL_SLEEPY = 10.0;
const UNSOLD_AFTER = 30.0;    // still here so long after a duel was bought: it can be bought again
const HEAR_TIME = 1.5;        // the other game answers an offer by then, or has no vote
const HEAR_DUEL = 5.0;         // ... an offer for a duel, said again until then
const AGAIN = 0.7;
const GRAB_EVERY = 1.0;
const SLEEPY = 60.0;          // no vote for so long after one was not used
const SPELL_WAIT = 0.4;       // the click on a button is no spell
const MOUSE_EVERY = 0.08;
const MOUSE_AGAIN = 0.5;      // ... at rest, too
const MOUSE_GONE = 1.5;       // nothing heard for so long: no longer there
const MOUSE_FAR = 3000;
const MOST_PRICE = 9999;
const RATE = 3.0;
const BURST = 12.0;

var CoopManager Mgr;
var CoopKeep Kept;            // ShopSeller: all of the map; ShopMine: we buy; ShopTheirs: they do
var LevelInfo ForLevel;
var int NumSellers;
var float ScanAt;
var byte Calls[32];           // what this seller calls out now (LINE_..., 0: nothing)
// our own sale
var int Round, MyPick, PeerPick;
var bool bPeerHeard;
var float OfferAt, PickAt, ToldAt;
// the partner's
var bool bBar;                // their offer stands
var bool bGrab;               // ... and we can click
var bool bAwait;              // ... or could, once we are free (a duel)
var float PeerOfferAt;
var int PeerRound, OurVote, BuyerPick;
var float GrabAt, SleepyUntil, NoSpellUntil;
var bool bLoose;              // the mouse button was up since the bar came
var int GrabHealth;
var float MouseIn, MouseSaidAt, MouseHeardAt;
var int SaidX, SaidY, MouseX, MouseY;
var float DrawnX, DrawnY, DrawnAt;
var float Tokens, TokensAt;
var string MsgBought, MsgWait, MsgHostSays, MsgVote, MsgDuelHost;

function Init(CoopManager m)
{
    Mgr = m;
    MsgBought = Mgr.Text("MsgShopBought");
    MsgWait = Mgr.Text("MsgShopWait");
    MsgHostSays = Mgr.Text("MsgShopHost");
    MsgVote = Mgr.Text("MsgShopVote");
    MsgDuelHost = Mgr.Text("MsgDuelHost");
}

function LevelReset()
{
    ClosePeer();
    Kept.ShopMine = None;
}

function LinkReset()
{
    ClosePeer();
}

function Build()
{
    local Characters c;

    ForLevel = Mgr.Level;
    NumSellers = 0;
    ScanAt = 0;
    OfferAt = 0;
    SleepyUntil = 0;
    NoSpellUntil = 0;
    MouseHeardAt = 0;
    MouseSaidAt = 0;
    GrabAt = 0;
    Tokens = BURST;
    TokensAt = 0;
    foreach Mgr.AllActors(class'Characters', c)
        if (c.CharacterSells != Sells_Nothing && NumSellers < ArrayCount(Kept.ShopSeller))
        {
            Calls[NumSellers] = 0;
            Kept.ShopSeller[NumSellers++] = c;
        }
}

// The sellers sell through our CoopVendor (each save takes it away again).
function Equip()
{
    local int i;
    local Characters c;
    local CoopVendor v;

    for (i = 0; i < NumSellers; i++)
    {
        c = Kept.ShopSeller[i];
        if (c == None || c.bDeleteMe || CoopVendor(c.managerVendor) != None || (c.managerVendor != None && Mgr.Player.CurrVendorManager == c.managerVendor))
            continue;
        if (c.managerVendor != None)
            c.managerVendor.Destroy();
        v = Mgr.Spawn(class'CoopVendor', , , c.Location);
        if (v == None)
            continue;
        v.Mgr = Mgr;
        v.SetVendor(c);
        c.managerVendor = v;
    }
}

// A duel that was paid, and we did not get there: its student offers it again.
function Unsold()
{
    local int i;
    local CoopVendor v;

    for (i = 0; i < NumSellers; i++)
    {
        if (Kept.ShopSeller[i] == None || Kept.ShopSeller[i].bDeleteMe)
            continue;
        v = CoopVendor(Kept.ShopSeller[i].managerVendor);
        if (v == None || v.SoldRank == 0 || v == Kept.ShopMine || Mgr.Level.TimeSeconds - v.SoldAt < UNSOLD_AFTER)
            continue;
        if (Kept.ShopSeller[i].DuelRank == 0)
            Kept.ShopSeller[i].DuelRank = v.SoldRank;
        v.SoldRank = 0;
    }
}

// The game's own sellers call out where only our player counts: told to the
// partner as it begins.
function CallTick()
{
    local int i;
    local byte k;
    local Characters c;

    for (i = 0; i < NumSellers; i++)
    {
        c = Kept.ShopSeller[i];
        k = 0;
        if (c == None || c.bDeleteMe)
            continue;
        if (c.IsInState('SayOutOfStockLine'))
            k = LINE_OUT;
        else if (c.IsInState('SayVendorLureLine'))
            k = LINE_LURE;
        if (k != 0 && k != Calls[i])
            Tell("L|"$c.Name$"|"$k);
        Calls[i] = k;
    }
}

// (not over a scene, nor what is said here already)
function HearCall(Characters c, int k)
{
    if (Mgr.InCutscene() || c.IsInVendorPopupState() || Kept.ShopTheirs != None || (k != LINE_OUT && k != LINE_LURE))
        return;
    // we stand there, too: it does not call us once more
    if (VSize2D(Mgr.Player.Location - c.Location) <= c.nLureDistance)
        c.bInLureRange = true;
    Speak(c, k, Mgr.Puppet);
}

// No save now: it would take the seller's sale away, or keep us held.
function bool Busy()
{
    return bGrab || (Mgr.Player != None && Mgr.Player.CurrVendorManager != None);
}

function float VoteTime(Characters c)
{
    if (c != None && c.IsDuelVendor())
        return DUEL_TIME;
    return VOTE_TIME;
}

function Characters Seller(string nm)
{
    local int i;

    for (i = 0; i < NumSellers; i++)
        if (Kept.ShopSeller[i] != None && !Kept.ShopSeller[i].bDeleteMe && string(Kept.ShopSeller[i].Name) == nm)
            return Kept.ShopSeller[i];
    return None;
}

function Tell(string s)
{
    if (Mgr.bConnected && Mgr.RemoteMap == Mgr.MapName())
        Mgr.SendPeer("SH|"$Mgr.MapName()$"|"$s);
}

function Tick(float dt)
{
    if (Mgr.Player == None)
        return;
    if (ForLevel != Mgr.Level)
        Build();
    if (Mgr.Level.TimeSeconds >= ScanAt)
    {
        ScanAt = Mgr.Level.TimeSeconds + 1;
        Equip();
        Unsold();
    }
    if (Kept.ShopMine != None)
    {
        if (OfferAt != 0 && !bPeerHeard && Kept.ShopMine.Vendor.IsDuelVendor() && Mgr.Level.TimeSeconds - ToldAt > AGAIN)
            TellOffer(Kept.ShopMine);
        Settle();
        if (Kept.ShopMine != None)
            Kept.ShopMine.FreeCheck();
    }
    CallTick();
    if (bGrab)
        VoteTick();
    else if (bAwait)
        AwaitTick();
    MouseTick(dt);
    if (Kept.ShopTheirs != None && (!Mgr.bConnected || Mgr.RemoteMap != Mgr.MapName()))
        ClosePeer();
}

// ---- our own sale (from CoopVendor)

function Begin(CoopVendor v)
{
    ClosePeer();
    Kept.ShopMine = v;
    OfferAt = 0;
    MyPick = 0;
}

function Finish(CoopVendor v)
{
    if (Kept.ShopMine != v)
        return;
    Kept.ShopMine = None;
    Tell("E");
}

function Said(CoopVendor v, string id)
{
    local int k;

    if (id == "" || v != Kept.ShopMine)
        return;
    for (k = 1; k <= LINE_LAST; k++)
        if (Line(v.Vendor, k) == id)
        {
            Tell("T|"$v.Vendor.Name$"|"$k);
            return;
        }
}

function string Line(Characters c, int k)
{
    switch (k)
    {
        case LINE_HARRY: return c.GetVendorHarryInquiryId();
        case LINE_SELL:  return c.GetSellDialogId();
        case LINE_HOWTO: return c.GetVendorInstructionId();
        case 4:          return c.GetVendorRanOutOfBeansId();
        case 5:          return c.GetVendorNotEnoughBeansId();
        case 6:          return c.GetVendorDeclineId();
        case 7:          return c.GetVendorTransactionDoneId();
        case LINE_OUT:   return c.GetVendorOutOfStockId();
        case LINE_LURE:  return c.GetVendorLureId();
    }
    return "";
}

function Offer(CoopVendor v)
{
    if (v != Kept.ShopMine)
        return;
    Round++;
    MyPick = VOTE_NONE;
    PeerPick = VOTE_THINKS;
    bPeerHeard = false;
    OfferAt = Mgr.Level.TimeSeconds;
    TellOffer(v);
}

function TellOffer(CoopVendor v)
{
    ToldAt = Mgr.Level.TimeSeconds;
    Tell("O|"$v.Vendor.Name$"|"$Round$"|"$v.nCurrPrice);
}

// Our click, as long as the button is down.
function Picked(CoopVendor v, int pick)
{
    if (v != Kept.ShopMine || pick == MyPick)
        return;
    v.ClickSound(pick == VOTE_YES);
    MyPick = pick;
    PickAt = Mgr.Level.TimeSeconds;
    Tell("P|"$Round$"|"$pick);
    Settle();
    if (Kept.ShopMine == v && v.IsInState('VendorTransaction') && HPConsole(Mgr.Player.Player.Console).bVendorBar && MyPick != VOTE_NONE)
        Mgr.ShowMsg(MsgWait, Mgr.RemoteName);
}

// The offer is answered as soon as nobody's vote can change it any more.
function Settle()
{
    local int k;
    local CoopVendor v;

    v = Kept.ShopMine;
    if (v == None || v.bDeleteMe || !v.IsInState('VendorTransaction') || OfferAt == 0)
        return;
    if (!Mgr.bIsHost && Mgr.bConnected && (PeerPick == VOTE_YES || PeerPick == VOTE_NO))
        k = PeerPick;
    else if (MyPick != VOTE_NONE && ((Mgr.bIsHost && !(MyPick == VOTE_YES && v.Vendor.IsDuelVendor())) || !Mgr.bConnected || !PeerStillVotes()))
        k = MyPick;
    if (k == 0)
        return;
    // (a duel takes the host along: never without their yes)
    if (k == VOTE_YES && PeerPick != VOTE_YES && !Mgr.bIsHost && Mgr.bConnected && v.Vendor.IsDuelVendor())
    {
        k = VOTE_NO;
        Mgr.ShowMsg(MsgDuelHost, Mgr.RemoteName);
    }
    else if (MyPick != VOTE_NONE && k != MyPick)
        Mgr.ShowMsg(MsgHostSays, Mgr.RemoteName);
    OfferAt = 0;                // (once)
    NoSpellUntil = Mgr.Level.TimeSeconds + SPELL_WAIT;
    v.Decide(k == VOTE_YES);
}

function bool PeerStillVotes()
{
    if (PeerPick != VOTE_THINKS || Mgr.RemoteMap != Mgr.MapName())
        return false;
    if (!bPeerHeard && Kept.ShopMine.Vendor.IsDuelVendor())
        return Mgr.Level.TimeSeconds - OfferAt < HEAR_DUEL;
    if (!bPeerHeard)
        return Mgr.Level.TimeSeconds - OfferAt < HEAR_TIME;
    return Mgr.Level.TimeSeconds - OfferAt < VoteTime(Kept.ShopMine.Vendor) + HEAR_TIME;
}

function Sold(CoopVendor v)
{
    if (v == Kept.ShopMine)
        Tell("S|"$v.Vendor.Name$"|"$v.nCurrPrice);
}

// ---- the partner's sale

function bool PeerMessage(out string parts[24], int n)
{
    local Characters c;
    local int k;

    if (parts[2] != "SH")
        return false;
    if (n < 5 || Mgr.Player == None || ForLevel != Mgr.Level || parts[3] != Mgr.MapName())
        return true;
    if (parts[4] == "E")
    {
        ClosePeer();
        return true;
    }
    Tokens = FMin(BURST, Tokens + (Mgr.Level.TimeSeconds - TokensAt) * RATE);
    TokensAt = Mgr.Level.TimeSeconds;
    if (Tokens < 1 || n < 7)
        return true;
    Tokens -= 1;
    if (parts[4] == "V")
    {
        if (Kept.ShopMine != None && OfferAt != 0 && int(parts[5]) == Round)
        {
            if (!bPeerHeard && MyPick != VOTE_NONE)
                Tell("P|"$Round$"|"$MyPick);
            bPeerHeard = true;
            PeerPick = Clamp(int(parts[6]), VOTE_NONE, VOTE_THINKS);
            Settle();
        }
        return true;
    }
    if (parts[4] == "P")
    {
        if (bBar && int(parts[5]) == PeerRound)
            BuyerPick = Clamp(int(parts[6]), VOTE_NONE, VOTE_NO);
        return true;
    }
    // (we buy something ourselves: ours is on the screen)
    if (Kept.ShopMine != None)
    {
        if (parts[4] == "O")
            Tell("V|"$int(parts[6])$"|"$VOTE_NONE);
        return true;
    }
    c = Seller(parts[5]);
    // (a save has just taken the sale away)
    if (c != None && CoopVendor(c.managerVendor) == None)
        Equip();
    if (c == None || CoopVendor(c.managerVendor) == None || Mgr.Puppet == None || VSize(Mgr.Puppet.Location - c.Location) > AT_SELLER)
    {
        if (parts[4] == "O" && Mgr.MayPeerSay())
            Mgr.LogMsg("shop: no offer from "$parts[5]$" for us, seller here "$(c != None)$", partner here "$(Mgr.Puppet != None));
        return true;
    }
    if (parts[4] == "L")
        HearCall(c, int(parts[6]));
    else if (parts[4] == "T")
    {
        k = Clamp(int(parts[6]), 1, LINE_LAST);
        OpenPeer(c);
        if (k > LINE_HOWTO)
            CloseBar();
        Speak(c, k, Mgr.Puppet);
    }
    else if (parts[4] == "S")
    {
        CloseBar();
        Mgr.ShowMsg(Mgr.StrReplace(Mgr.StrReplace(MsgBought, "{item}", Mgr.Text("ShopItem"$int(c.CharacterSells))), "{n}",
            string(Clamp(int(parts[6]), 0, MOST_PRICE))), Mgr.RemoteName);
    }
    // (said again: they have not heard our answer yet)
    else if (parts[4] == "O" && n >= 8 && bBar && Kept.ShopTheirs == c && int(parts[6]) == PeerRound)
    {
        if (bGrab || bAwait)
            Tell("V|"$PeerRound$"|"$VOTE_THINKS);
        else
            Tell("V|"$PeerRound$"|"$OurVote);
    }
    else if (parts[4] == "O" && n >= 8)
    {
        OpenPeer(c);
        PeerRound = int(parts[6]);
        PeerOfferAt = Mgr.Level.TimeSeconds;
        bAwait = false;
        BuyerPick = VOTE_NONE;
        OurVote = VOTE_NONE;
        bBar = true;
        CoopVendor(c.managerVendor).LoadBar(Clamp(int(parts[7]), 0, MOST_PRICE));
        if (MayVote(c))
            Grab();
        else if (c.IsDuelVendor())
        {
            bAwait = true;
            Tell("V|"$PeerRound$"|"$VOTE_THINKS);
        }
        else
            Tell("V|"$PeerRound$"|"$VOTE_NONE);
    }
    return true;
}

// Their sale is shown: the beans stay on the screen.
function OpenPeer(Characters c)
{
    if (Kept.ShopTheirs == c)
        return;
    ClosePeer();
    Kept.ShopTheirs = c;
    Mgr.Player.managerStatus.GetStatusGroup(class'StatusGroupJellybeans').SetEffectTypeToPermanent();
}

function ClosePeer()
{
    CloseBar();
    if (Kept.ShopTheirs == None)
        return;
    Kept.ShopTheirs = None;
    if (Mgr.Player != None && Mgr.Player.managerStatus != None)
        Mgr.Player.managerStatus.GetStatusGroup(class'StatusGroupJellybeans').SetEffectTypeToNormal();
}

function CloseBar()
{
    Release();
    bBar = false;
    bAwait = false;
}

// The seller speaks, or the buyer asks (whose figure that is). Returns how long.
function float Speak(Characters c, int k, Actor buyer)
{
    local string id, s;
    local Sound snd;
    local float secs;
    local Actor who;

    id = Line(c, k);
    if (id == "")
        return 0;
    if (c.IsDuelVendor())
        s = Localize("All", id, "HPMenu");
    else
    {
        s = Localize("all", id, "HPdialog");
        snd = Sound(DynamicLoadObject("AllDialog."$id, class'Sound'));
    }
    secs = Len(s) * 0.01 + 3.0;
    who = c;
    if (k == LINE_HARRY && buyer != None)
        who = buyer;
    if (snd != None)
    {
        secs = Mgr.Player.GetSoundDuration(snd);
        who.PlaySound(snd, SLOT_Talk, , , 10000.0, , true);
    }
    s = c.HandleFacialExpression(s, secs, k == LINE_HARRY || k == LINE_HOWTO);
    Mgr.Player.myHUD.SetSubtitleText(s, secs);
    if (k != LINE_HARRY && k != LINE_HOWTO && c.IsInState('VendorIdle'))
        c.PlayAnim(c.GetTalkAnimName(), , 0.4);
    return secs;
}

// ---- our vote on it

function bool MayVote(Characters c)
{
    local float wait;

    if (c.IsDuelVendor())
        wait = SLEEPY - DUEL_SLEEPY;
    return Mgr.Level.TimeSeconds >= SleepyUntil - wait && Mgr.Level.TimeSeconds - GrabAt >= GRAB_EVERY
        && (c.IsDuelVendor() || VSize(Mgr.Player.Location - c.Location) < NEAR) && Free();
}

function bool Free()
{
    local harry h;

    h = Mgr.Player;
    return Mgr.Level.Pauser == "" && h.IsInState('PlayerWalking') && h.Physics == PHYS_Walking && h.CarryingActor == None && !Mgr.bDowned && h.CurrVendorManager == None
        && !CoopExtMain(Mgr.Ext).Match.Running() && !HPHud(h.myHUD).bCutSceneMode && !HPConsole(h.Player.Console).menuBook.bIsOpen;
}

// In the air, in a book, hurt: the buttons come as soon as we are free.
function AwaitTick()
{
    if (Kept.ShopTheirs == None || Kept.ShopTheirs.bDeleteMe || Mgr.Level.TimeSeconds - PeerOfferAt > DUEL_TIME)
    {
        bAwait = false;
        Tell("V|"$PeerRound$"|"$VOTE_NONE);
    }
    else if (MayVote(Kept.ShopTheirs))
        Grab();
}

function Grab()
{
    bAwait = false;
    bGrab = true;
    bLoose = false;
    GrabAt = Mgr.Level.TimeSeconds;
    GrabHealth = Mgr.Player.GetHealthCount();
    Mgr.Player.bKeepStationary = true;
    CoopVendor(Kept.ShopTheirs.managerVendor).SetConsoleVendorBarFlags(true);
    Mgr.ShowMsg(MsgVote, Mgr.RemoteName);
    Tell("V|"$PeerRound$"|"$VOTE_THINKS);
}

function Release()
{
    local HPConsole con;

    if (!bGrab)
        return;
    bGrab = false;
    NoSpellUntil = Mgr.Level.TimeSeconds + SPELL_WAIT;
    if (Mgr.Player == None)
        return;
    // (our own sale has begun: it keeps us)
    if (Mgr.Player.CurrVendorManager == None)
        Mgr.Player.bKeepStationary = false;
    con = HPConsole(Mgr.Player.Player.Console);
    con.bVendorBar = false;
    if (!con.menuBook.bIsOpen)
    {
        con.bUWindowActive = false;
        con.Viewport.bShowWindowsMouse = false;
    }
}

function VoteTick()
{
    local CoopVendor v;
    local int k;
    local bool bLate;

    bLate = Mgr.Level.TimeSeconds - PeerOfferAt > VoteTime(Kept.ShopTheirs);
    if (Kept.ShopTheirs != None && !Kept.ShopTheirs.bDeleteMe)
        v = CoopVendor(Kept.ShopTheirs.managerVendor);
    // hurt, caught by a scene, too late: we go on, without a vote
    if (v == None || !Free() || Mgr.Player.GetHealthCount() < GrabHealth || bLate)
    {
        if (bLate)
            SleepyUntil = Mgr.Level.TimeSeconds + SLEEPY;
        Release();
        Tell("V|"$PeerRound$"|"$VOTE_NONE);
        return;
    }
    if (Mgr.Player.bVendorReply == 0)
        bLoose = true;
    if (!bLoose)
        return;
    k = v.Clicked();
    if (k == 0)
        return;
    v.ClickSound(k == VOTE_YES);
    OurVote = k;
    if (k == VOTE_YES && v.Vendor.IsDuelVendor())
        CoopExtMain(Mgr.Ext).Session.Agree(v.Vendor.DuelRank);
    Release();
    Tell("V|"$PeerRound$"|"$k);
}

// ---- the mouse at the bar

function MouseTick(float dt)
{
    local CoopVendor v;
    local float x, y;
    local int mx, my;

    MouseIn -= dt;
    if (MouseIn > 0)
        return;
    MouseIn = MOUSE_EVERY;
    if (bGrab && Kept.ShopTheirs != None)
        v = CoopVendor(Kept.ShopTheirs.managerVendor);
    else if (Kept.ShopMine != None && OfferAt != 0)
        v = Kept.ShopMine;
    if (v == None || !Mgr.bConnected || Mgr.RemoteMap != Mgr.MapName())
        return;
    v.MouseSpot(x, y);
    mx = Clamp(int(x), -MOUSE_FAR, MOUSE_FAR);
    my = Clamp(int(y), -MOUSE_FAR, MOUSE_FAR);
    if (mx == SaidX && my == SaidY && Mgr.Level.TimeSeconds - MouseSaidAt < MOUSE_AGAIN)
        return;
    SaidX = mx;
    SaidY = my;
    MouseSaidAt = Mgr.Level.TimeSeconds;
    Mgr.SendPeer("BM|"$CoopExtMain(Mgr.Ext).Pages.PG_SHOP$"|-1|0|0|"$mx$"|"$my);
}

function PeerMouse(int x, int y)
{
    MouseX = Clamp(x, -MOUSE_FAR, MOUSE_FAR);
    MouseY = Clamp(y, -MOUSE_FAR, MOUSE_FAR);
    if (Mgr.Level.TimeSeconds - MouseHeardAt > MOUSE_GONE)
    {
        DrawnX = MouseX;
        DrawnY = MouseY;
    }
    MouseHeardAt = Mgr.Level.TimeSeconds;
}

function DrawMouse(Canvas Canvas, CoopVendor v)
{
    local float f;

    if (MouseHeardAt == 0 || Mgr.Level.TimeSeconds - MouseHeardAt > MOUSE_GONE)
        return;
    f = FClamp((Mgr.Level.TimeSeconds - DrawnAt) * 18, 0, 1);
    DrawnAt = Mgr.Level.TimeSeconds;
    DrawnX += (MouseX - DrawnX) * f;
    DrawnY += (MouseY - DrawnY) * f;
    v.DrawPeerMouse(Canvas, DrawnX, DrawnY);
}

// The mouse belongs to the bar.
function bool TakesClicks()
{
    return bGrab || (Kept.ShopMine != None && Kept.ShopMine.bAsks) || Mgr.Level.TimeSeconds < NoSpellUntil;
}

// ---- on the screen

function Draw(Canvas Canvas, HPHud Hud)
{
    local CoopVendor v;
    local Color save;

    if (!bBar || Kept.ShopTheirs == None || Kept.ShopTheirs.bDeleteMe || Hud == None || Hud.bHideHud || Hud.bCutSceneMode)
        return;
    v = CoopVendor(Kept.ShopTheirs.managerVendor);
    if (v == None || HPConsole(Mgr.Player.Player.Console).menuBook.bIsOpen)
        return;
    save = Canvas.DrawColor;
    Canvas.DrawColor.R = 255;
    Canvas.DrawColor.G = 255;
    Canvas.DrawColor.B = 255;
    v.DrawVendorBar(Canvas);
    Canvas.DrawColor = save;
}

// Who is for it, who is against it: the names beside the buttons.
function DrawVotes(Canvas Canvas, CoopVendor v)
{
    if (!Mgr.bConnected)
        return;
    if (v == Kept.ShopMine)
    {
        DrawVote(Canvas, v, MyPick, Mgr.PlayerName, 0);
        DrawVote(Canvas, v, PeerPick, Mgr.RemoteName, MyPick);
    }
    else
    {
        DrawVote(Canvas, v, BuyerPick, Mgr.RemoteName, 0);
        DrawVote(Canvas, v, OurVote, Mgr.PlayerName, BuyerPick);
    }
    DrawMouse(Canvas, v);
}

// other: the vote written there already.
function DrawVote(Canvas Canvas, CoopVendor v, int pick, string nm, int other)
{
    local float x, y, xl, yl;
    local Font f;

    if (pick != VOTE_YES && pick != VOTE_NO)
        return;
    if (CoopExtMain(Mgr.Ext).HudParts == None)
        return;
    f = CoopExtMain(Mgr.Ext).HudParts.VoteFont(Canvas, HPHud(Mgr.Player.myHUD));
    if (f == None)
        return;
    v.VoteSpot(Canvas, pick == VOTE_YES, x, y);
    Canvas.Font = f;
    Canvas.StrLen(nm, xl, yl);
    if (pick == other)
        y += yl;
    CoopExtMain(Mgr.Ext).HudParts.DrawCoopName(Canvas, nm, x, y, f);
}

defaultproperties
{
}
