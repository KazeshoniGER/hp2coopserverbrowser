//================================================================================
// CoopExtGoodies - beans and other items that the game throws out, the same
// in both games.
//
// A chest, a jar or a box hit by a spell throws out items of its own choice:
// how many, which colour, where they fly. Each game would choose its own, so
// the players would see different beans and could collect more than the
// level holds. With the partner on the map the host's game chooses: the
// guest's game drops what it throws out itself and shows the host's items
// (GB), with the same colour and the same path, and puts them where they
// came to rest in the host's game (GL). Who picks one up takes it in both
// games (GP), so every item is collected once. What an enemy drops (a gnome
// beans, a Bowtruckle bark) falls only in the game that runs the enemy: if
// that is the guest's, it asks the host for the item (GA).
//
// In a duel that one of us plays and the other watches, the game of the one
// who plays chooses instead (the guest's: DUEL_ITEMS at most). What it
// threw out before the other one watched is shared as soon as they do.
//
// Chocolate frogs hop about by chance: each hop of the choosing game's frog
// goes to the other (GF), whose frog makes the same one and else sits
// still. The host's frogs jump out of the way of both players. What a gnome
// picks up is gone in both games (GX). Frogs and gnomes are the game's own
// classes: they are led from here.
//
// Items placed in the level are the same in both games anyway; they are
// synced by name (CoopManager PICK). A guest who has started this map anew
// still has what was collected before: once they are together it names what it
// has (GI), and the host says what of that is gone (GN).
//
// Whatever still went apart is put right: the choosing game says over and
// over which of its numbers still lie about (GS). What is not among them
// goes in the other game, too, and what the other one had taken it says again.
//
// What was left lying is still there when the players come back to a map
// (the game keeps it, the level's own marks it does not). So each of these
// is marked itself, and is told again like what the partner has missed.
//
// From the partner only: a number from our own list of items or a wizard
// card's (never a class name), a colour from the game's own 17, a place near
// one of the players, at most ITEM_RATE a second and 256 at once. Nothing
// else is spawned.
//================================================================================

class CoopExtGoodies extends Object;

const LOOSE_BATCH = 8;         // items from before the partner came, told at once
const CARDS = 100;            // kinds of items: a wizard card is this and its number
const LAST_CARD = 101;
const DUEL_ITEMS = 8;         // each duel map has two chests with four each
const DUEL_KINDS = 7;         // ... beans, or a frog if the player is hurt
const SAVED_NEAR = 60.0;      // the same item of our save, as it lies in both games
const GUEST_IDS = 1000000;    // the numbers of what the guest's game chose
const SCAN_EVERY = 0.1;
const ITEM_RATE = 30.0;
const ITEM_BURST = 60.0;
const NEAR_PLAYER = 4000.0;   // an item of the partner's far from both players is not taken
const DROP_REACH = 400.0;     // an enemy's drop is this near it
const ROB_REACH = 200.0;      // a gnome this near the player may be robbing it
const GNOME_REACH = 300.0;    // ... or picking something up
const SHY = 100.0;            // a frog jumps away from a player this near
const HOP_RATE = 10.0;        // frogs' hops we take per second
const HOP_MAX = 400.0;        // how far a frog hops
const ASK_LEN = 700;          // names in one GI, in letters (CoopLink.BODY_MAX)
const LATE_TIME = 15.0;       // seconds after a break in which LateFind helps ...
const LATE_EVERY = 60.0;      // ... with so many items at most in this time
const TELL_AFTER = 2.0;
const REPEAT_EVERY = 1.0;     // we choose: two of what lies about are told again
const ASK_AGAIN = 30.0;       // seconds: after a break the guest asks anew, not more often
const MAX_ASKS = 60;          // ... and how many of these a guest needs at most on a map
const GS_SPAN = 64;           // numbers in one GS, one bit each
const SETTLE_MAX = 5.0;       // the host sends where an item lies after this at the latest

var CoopManager Mgr;
var CoopKeep Kept;
var CoopExtFoes Foes;
var CoopExtMatch Match;
var LevelInfo ForLevel;

var int ItemId[256];
var float ItemAt[256];
var byte bSettled[256];       // 0: ours, still flying; 1: lies; 2: the partner's, its place is still to come
var int NumItems, ItemHint, NextId;
var int HighId;               // the highest number in the list so far
var bool bFull;               // one had no room: the partner does not know of it
var bool bLoose;              // ... and some of it is still to be told (ShareLoose)
var bool bSharing;            // we choose, and the partner is here to see it
var int DuelItems;            // host: what the guest threw out in duels of this level
var bool bBaseDone;
var bool bRoom;               // every item of the level's own is known
var vector FrogAt[32];        // where it sat last
var byte bHops[32];           // it is in the air, the partner knows
var int NumFrogs;
var string Wants[128];        // per enemy: what a gnome is after
var int Holds[128];           // ... and how much it has
var float ScanAt, Tokens, TokensAt, Hops, HopsAt;
var int NumAsked;             // guest: so many of the level's own items named to the host
var bool bAskedAll;
var float AskedAt;            // the asking began (guest), was allowed anew (host)
var bool bTellAgain;          // ... and we have not told them again what we took
var float LateAt;             // host: see LateFind
var float FilledAt;           // ... when LateLeft was filled up last
var int LateLeft;
var int TellFrom;             // TellAgain: the next entry ...
var float TellAt;             // ... and not before
var bool bRepeats;            // all are told: slowly over again
var int SweepFrom;            // GS: the next number to tell of
var bool bSwept;              // guest: we have heard of all numbers from the first on
var bool bMeetAgain;          // the link broke, or the partner was elsewhere
var string Mine[48];          // what we picked up last: told again after a break (it may have got lost)
var int NumMine, MineSent;
var int NumTold;              // guest: answers taken, one for each GI at most
var int NumAsks;              // GI: sent and not answered (guest), answered on this map (host)

function Init(CoopManager m, CoopExtFoes f)
{
    Mgr = m;
    Foes = f;
}

// The partner's game shows what ours throws out, or the other way round.
function bool Together()
{
    return Foes.bPartnerHere || Match.OneDuel();
}

// Guest: the host is on this map, but we do not share it yet: it has not told
// us (after a level start or a break) whether it is the same world, or has
// done so just now.
function bool InBetween()
{
    return !Mgr.bIsHost && Foes.PartnerHere() && !CoopExtMain(Mgr.Ext).Session.OldWorld();
}

function bool WeChoose()
{
    if (Match.OneDuel())
        return Match.OurDuel();
    return Mgr.bIsHost;
}

static function class<HProp> Kind(int k)
{
    switch (k)
    {
        case 0: return class'Jellybean';
        case 1: return class'BlueJellyBean';
        case 2: return class'GreenJellyBean';
        case 3: return class'GreenPurpleCheckerBean';
        case 4: return class'RedBlackStripeBean';
        case 5: return class'SpottedJellyBean';
        case 6: return class'ChocolateFrog';
        case 7: return class'FlobberwormMucus';
        case 8: return class'WiggentreeBark';
        case 9: return class'DD39WWellCauldronBottle';
    }
    return None;
}

static function int KindOf(Actor a)
{
    local class c;
    local WizardCardIcon w;

    // (asked for every item of the level: no calls)
    c = a.Class;
    if (c == class'Jellybean')
        return 0;
    if (c == class'BlueJellyBean')
        return 1;
    if (c == class'GreenJellyBean')
        return 2;
    if (c == class'GreenPurpleCheckerBean')
        return 3;
    if (c == class'RedBlackStripeBean')
        return 4;
    if (c == class'SpottedJellyBean')
        return 5;
    if (c == class'ChocolateFrog')
        return 6;
    if (c == class'FlobberwormMucus')
        return 7;
    if (c == class'WiggentreeBark')
        return 8;
    if (c == class'DD39WWellCauldronBottle')
        return 9;
    w = WizardCardIcon(a);
    if (w != None && w.Id > 0 && w.Id <= LAST_CARD)
        return CARDS + w.Id;
    return -1;
}

function int Slot(HProp p)
{
    local int i, k;

    if (p == None)
        return -1;
    k = ItemHint;
    for (i = 0; i < NumItems; i++)
    {
        if (k >= NumItems)
            k = 0;
        if (Kept.Item[k] == p)
        {
            ItemHint = k + 1;
            return k;
        }
        k++;
    }
    return -1;
}

// The entry after the last one found, see CoopKeep.NextPlaced.
function bool NextItem(HProp p)
{
    if (ItemHint >= NumItems)
        ItemHint = 0;
    if (ItemHint >= NumItems || Kept.Item[ItemHint] != p)
        return false;
    ItemHint++;
    return true;
}

function int SlotOfId(int id)
{
    local int i;

    for (i = 0; i < NumItems; i++)
        if (Kept.Item[i] != None && ItemId[i] == id)
            return i;
    return -1;
}

// A free entry for an item, -1: none.
function int FreeSlot()
{
    local int i;

    for (i = 0; i < NumItems; i++)
        if (Kept.Item[i] == None || Kept.Item[i].bDeleteMe)
            return i;
    if (NumItems < ArrayCount(Kept.Item))
        return NumItems;
    return -1;
}

function int AddItem(HProp p, int id)
{
    local int i;

    i = FreeSlot();
    if (i < 0)
    {
        bFull = true;
        return i;
    }
    HighId = Max(HighId, id);
    NumItems = Max(NumItems, i + 1);
    Kept.Item[i] = p;
    ItemId[i] = id;
    ItemAt[i] = Mgr.Level.TimeSeconds;
    bSettled[i] = 0;
    return i;
}

static function bool Taken(HProp p)
{
    return p == None || p.bDeleteMe || p.bHidden || p.IsInState('PickupProp');
}

function Tick(float dt)
{
    local HProp p;
    local int i, k;
    local bool bTogether, bChoose;

    if (Mgr.Player == None)
        return;
    if (ForLevel != Mgr.Level)
    {
        ForLevel = Mgr.Level;
        Kept.ClearPlaced();
        for (i = 0; i < ArrayCount(Kept.Item); i++)
            Kept.Item[i] = None;
        NumItems = 0;
        DuelItems = 0;
        bSharing = false;
        bLoose = false;
        bRoom = true;
        bBaseDone = false;
        ScanAt = 0;
        NumFrogs = 0;
        NumAsked = 0;
        NumAsks = 0;
        NumTold = 0;
        bAskedAll = false;
        AskedAt = 0;
        bMeetAgain = false;
        bTellAgain = false;
        LateAt = 0;
        FilledAt = 0;
        TellFrom = ArrayCount(ItemId);
        TellAt = 0;
        bRepeats = false;
        SweepFrom = 0;
        bSwept = false;
        HighId = 0;
        bFull = false;
        LateLeft = 0;
        NumMine = 0;
        for (i = 0; i < ArrayCount(Mine); i++)
            Mine[i] = "";
        MineSent = 0;
        for (i = 0; i < ArrayCount(Wants); i++)
            Wants[i] = "";
    }
    GnomeTick();
    FrogTick(dt);
    if (Mgr.Level.TimeSeconds < ScanAt)
        return;
    ScanAt = Mgr.Level.TimeSeconds + SCAN_EVERY;
    bTogether = Together();
    if (!bTogether)
    {
        bMeetAgain = true;
        bTellAgain = true;
        bSwept = false;
    }
    // (once we know that both are in the same world)
    else if (bTellAgain && CoopExtMain(Mgr.Ext).Session.SameWorld())
    {
        bTellAgain = false;
        MineSent = Max(0, NumMine - ArrayCount(Mine));
        LateAt = Mgr.Level.TimeSeconds;
        if (FilledAt == 0 || LateAt - FilledAt > LATE_EVERY)
        {
            FilledAt = LateAt;
            LateLeft = ArrayCount(Mine);
        }
        // ... and what lies about, once they have told us what they took
        TellFrom = 0;
        TellAt = LateAt + TELL_AFTER;
        bRepeats = false;
        SweepFrom = 0;
    }
    if (bTogether && bMeetAgain)
    {
        bMeetAgain = !Mgr.bIsHost && AskedAt > 0 && Mgr.Level.TimeSeconds - AskedAt < ASK_AGAIN;
        if (!bMeetAgain)
        {
            NumAsked = 0;
            NumTold = 0;
            bAskedAll = false;
            if (!Mgr.bIsHost)
                NumAsks = 0;
        }
    }
    for (i = 0; i < 4 && bTogether && MineSent < NumMine && Mgr.LinkHasRoom(); i++)
    {
        Mgr.SendPeer(Mine[MineSent % ArrayCount(Mine)]);
        MineSent++;
    }
    if (bTogether && WeChoose() && Mgr.Level.TimeSeconds > TellAt)
    {
        TellAgain();
        // and over again, slowly: the partner may have missed one
        if (TellFrom >= NumItems)
        {
            TellFrom = 0;
            bRepeats = true;
        }
        if (bRepeats)
        {
            TellAt = Mgr.Level.TimeSeconds + REPEAT_EVERY;
            // (not before the partner has heard of everything, see ShareLoose)
            if (bSharing && !bLoose && !bTellAgain && !bFull && Mgr.LinkHasRoom())
                TellLying();
        }
    }
    if (bTogether && bBaseDone && !Mgr.bIsHost && !bAskedAll && Mgr.LinkHasRoom())
        AskGone();
    bChoose = WeChoose();
    ListFrogs(bTogether && bChoose);
    // before anything is thrown out; the marks stay in saves of this level
    // (an older save has none: no telling what is its own)
    if (Mgr.Level.Group != 'CoopOwn' && Mgr.Level.TimeSeconds < 10)
    {
        Mgr.Level.Group = 'CoopOwn';
        foreach Mgr.DynamicActors(class'HProp', p)
            if (!LeftHere(p))
                p.Group = 'CoopOwn';
    }

    // (what is thrown out now is looked at in a moment: when we know, or when
    // the scene is over, which throws out its own in both games)
    if (bBaseDone && (Foes.InBigScene() || (!bTogether && InBetween())))
        return;
    foreach Mgr.DynamicActors(class'HProp', p)
    {
        k = KindOf(p);
        if (k < 0 || p.bDeleteMe || Kept.NextPlaced(p) || NextItem(p) || Slot(p) >= 0 || Kept.IsPlaced(p))
            continue;
        if (p.Group == '')
            p.Group = 'CoopThrown';
        // what is here at the start is the level's own
        if (!bBaseDone || !bTogether)
        {
            // (or, in a save, thrown out before it was made: a partner whose
            // map started anew does not have it)
            if (bChoose && p.Owner == None && (bBaseDone
                || (Mgr.Level.Group == 'CoopOwn' && !LevelsOwn(p))))
                p.Group = 'CoopLoose';
            // (guest: the host's game knows which of these still lie there)
            // (not of what we paid for and have not picked up)
            else if (!bBaseDone && !Mgr.bIsHost && Mgr.Level.Group == 'CoopOwn' && !LevelsOwn(p) && p.Group != 'CoopBought')
                p.Group = 'CoopSaved';
            bRoom = Kept.AddPlaced(p) && bRoom;
            continue;
        }
        // on its way to the player or into the cauldron, or a vendor's
        // (what the guest's own game threw out goes even while it flies)
        if (p.Owner != None || p.IsInState('DropOffProp') || (bChoose && Taken(p)))
            continue;
        if (bChoose)
            Announce(p, k);
        else if (Bought(p, k))
        {
            p.Group = 'CoopBought';
            Kept.AddPlaced(p);   // (paid for here; CoopExtProgress tells the host)
        }
        else if (bRoom)
        {
            // the other game throws out the items for both
            i = -1;
            if (!Mgr.bIsHost && Foes.bPartnerHere)
                i = DroppedBy(p, k);
            if (i >= 0)
                Mgr.SendPeer("GA|"$Foes.FName[i]$"|"$Describe(p, k));
            p.Destroy();
        }
    }
    bBaseDone = true;
    if (bSharing != (bChoose && bTogether))
    {
        bSharing = !bSharing;
        bLoose = bSharing;
    }
    if (bLoose && Mgr.LinkHasRoom())
        bLoose = ShareLoose();

    // where each item of ours came to rest
    for (i = 0; i < NumItems; i++)
    {
        p = Kept.Item[i];
        if (p == None || bSettled[i] != 0 || Taken(p))
            continue;
        if (p.Physics == PHYS_Falling && VSize(p.Velocity) > 1
            && Mgr.Level.TimeSeconds - ItemAt[i] < SETTLE_MAX)
            continue;
        bSettled[i] = 1;
        Mgr.SendPeer("GL|"$ItemId[i]$"|"$int(p.Location.X)$"|"$int(p.Location.Y)$"|"$int(p.Location.Z));
    }
}

// A vendor beside it has just sold it to us.
function bool Bought(HProp p, int k)
{
    local Characters c;

    if (k != 7 && k != 8 && k < CARDS)
        return false;
    foreach Mgr.RadiusActors(class'Characters', c, 250, p.Location)
        if (c.managerVendor != None && (CoopVendor(c.managerVendor) == None || CoopVendor(c.managerVendor).JustSold()))
            return true;
    return false;
}

// What was thrown out here before the partner came, a few at a time. True:
// there is more.
function bool ShareLoose()
{
    local HProp p;
    local int k, n;

    foreach Mgr.DynamicActors(class'HProp', p)
    {
        if (p.Group != 'CoopLoose' || Taken(p) || Slot(p) >= 0)
            continue;
        if (n >= LOOSE_BATCH)
            return true;
        n++;
        k = KindOf(p);
        p.Group = 'CoopThrown';
        if (k >= 0)
            Announce(p, k);
    }
    return false;
}

// p was in the level from the start.
function bool LevelsOwn(HProp p)
{
    return p.Group == 'CoopOwn';
}

// ... or was thrown out there during an earlier visit.
static function bool LeftHere(HProp p)
{
    return p.Group == 'CoopThrown' || p.Group == 'CoopLoose' || p.Group == 'CoopSaved' || p.Group == 'CoopBought';
}

static function string Describe(HProp p, int k)
{
    return k$"|"$int(p.Location.X)$"|"$int(p.Location.Y)$"|"$int(p.Location.Z)
        $"|"$int(p.Velocity.X)$"|"$int(p.Velocity.Y)$"|"$int(p.Velocity.Z)$"|"$Skin(p);
}

// We choose: from now on this item is the same one in both games.
function Announce(HProp p, int k)
{
    local int i;

    if (!Mgr.bIsHost)
        NextId = Max(NextId, GUEST_IDS);
    i = AddItem(p, NextId);
    if (i < 0)
    {
        Kept.AddPlaced(p);
        return;
    }
    NextId++;
    Mgr.SendPeer("GB|"$ItemId[i]$"|"$Describe(p, k));
}

// The enemy we run that has just dropped p (-1: none). A drop starts right
// above the enemy, or above the player it robs; a chest's items start lower.
function int DroppedBy(HProp p, int k)
{
    local int i;
    local float slack;

    for (i = 0; i < Foes.NumFoes; i++)
    {
        if (!Drops(i, k) || !Foes.RanHere(i, true) || VSize(Foes.FoePlace(i) - p.Location) > DROP_REACH)
            continue;
        // a thrown gnome was still flying when we last looked
        slack = 0;
        if (!Foes.Alive(i))
            slack = 120;
        // bark falls only once, from a defeated one: it may lie there already
        if (k == 8 && !Foes.Alive(i))
            slack = DROP_REACH;
        if (Above(p.Location, Foes.FoePlace(i), Foes.FHeight[i], slack)
            || ((k == 0 || k == 9) && VSize(Foes.FoePlace(i) - Mgr.Player.Location) < ROB_REACH && Above(p.Location, Mgr.Player.Location, Mgr.Player.CollisionHeight, 0)))
            return i;
    }
    return -1;
}

// (a gnome has potions, too)
function bool Drops(int i, int k)
{
    return Foes.FDrops[i] == k || (k == 9 && Foes.FDrops[i] == 0);
}

static function bool Above(vector L, vector who, float height, float slack)
{
    local vector D;

    D = L - who;
    if (D.Z < height - slack || D.Z > height + 70 + slack)
        return false;
    D.Z = 0;
    return VSize(D) < 90 + slack;
}

static function int Skin(HProp p)
{
    if (Jellybean(p) != None)
        return Jellybean(p).iSkinTexture;
    return 0;
}

// p has just been thrown out and Tick has not looked at it yet.
function bool Fresh(HProp p)
{
    return KindOf(p) >= 0 && bBaseDone && bRoom && ForLevel == Mgr.Level && Together() && !Foes.InBigScene()
        && p.Owner == None && !p.IsInState('DropOffProp') && !Kept.IsPlaced(p);
}

// The local player picked p up. True: it is one of the shared items, the
// partner's game takes the same one (GP); CoopManager sends nothing more.
function bool OwnPickup(HProp p)
{
    local int i;

    i = Slot(p);
    if (i < 0 && Fresh(p))
    {
        // our own copy: Tick takes it away, the partner's comes
        if (!WeChoose())
            return true;
        Announce(p, KindOf(p));
        i = Slot(p);
    }
    if (i < 0)
        return false;
    // it stays in the list until it is gone: it counts only when it has
    // reached the corner of the screen
    if (ItemId[i] >= 0)
    {
        Took("GP|"$ItemId[i]);
        Mgr.SendPeer("GP|"$ItemId[i]);
    }
    ItemId[i] = -1;
    return true;
}

// Host: they took one their save had, before they heard which of ours it is.
function PeerTookSaved(int k, vector loc)
{
    local int i;

    if (!Mgr.bIsHost || VSize(loc - Mgr.RLoc) > Mgr.PICKUP_REACH)
        return;
    for (i = 0; i < NumItems; i++)
        if (ItemId[i] >= 0 && !Taken(Kept.Item[i]) && VSize(Kept.Item[i].Location - loc) < SAVED_NEAR
            && Mgr.SameKind(KindOf(Kept.Item[i]), k))
        {
            Mgr.SendPeer("GP|"$ItemId[i]);
            Mgr.TakeForPeer(Kept.Item[i]);
            ItemId[i] = -1;
            return;
        }
}

// p is one of the shared items (a pickup by name never stands for it).
function bool Shared(HProp p)
{
    return Slot(p) >= 0;
}

function LinkReset()
{
    bMeetAgain = true;
    bTellAgain = true;
}

// Host: the guest took p, but is not near it. Right after a break they tell us
// again what they took, and have walked on since: a bean, a card and the like
// (not what the story needs) goes all the same, a limited number of times.
function bool LateFind(HProp p)
{
    if (LateLeft <= 0 || Mgr.Level.TimeSeconds - LateAt > LATE_TIME || !LevelsOwn(p)
        || (KindOf(p) < 0 && !p.IsA('ChallengeStar')))
        return false;
    LateLeft--;
    return true;
}

// We choose, and they are back: what we threw out and still lies here, a few
// at a time. (Whoever has it already ignores it.)
function TellAgain()
{
    local int n;
    local HProp p;

    while (TellFrom < NumItems && n < 2 && Mgr.LinkHasRoom())
    {
        p = Kept.Item[TellFrom];
        if (!Taken(p) && ItemId[TellFrom] >= 0 && p.Owner == None)
        {
            Mgr.SendPeer("GB|"$ItemId[TellFrom]$"|"$Describe(p, KindOf(p)));
            bSettled[TellFrom] = 0;   // (where it lies follows)
            n++;
        }
        TellFrom++;
    }
}

// We choose: which of the next GS_SPAN numbers still lie about. All of them
// have been told before (GB comes in the same order). The host's own numbers
// first, then those of a duel the guest has played.
function TellLying()
{
    local int i, d, bitsA, bitsB;

    if (!Mgr.bIsHost)
        SweepFrom = Max(SweepFrom, GUEST_IDS);
    for (i = 0; i < NumItems; i++)
    {
        d = ItemId[i] - SweepFrom;
        if (ItemId[i] < 0 || d < 0 || d >= GS_SPAN || Kept.Item[i] == None || Kept.Item[i].bDeleteMe)
            continue;
        if (d < 32)
            bitsA = bitsA | (1 << d);
        else
            bitsB = bitsB | (1 << (d - 32));
    }
    i = SweepFrom;
    SweepFrom += GS_SPAN;
    if (Mgr.bIsHost && i < GUEST_IDS && SweepFrom >= NextId && HighId >= GUEST_IDS)
        SweepFrom = GUEST_IDS;
    else if (SweepFrom > HighId)
        SweepFrom = 0;
    Mgr.SendPeer("GS|"$i$"|"$bitsA$"|"$bitsB$"|"$int(SweepFrom == 0));
}

// They choose: of these numbers only those with a bit still lie there.
function PeerLying(int from, int bitsA, int bitsB, bool bLast)
{
    local int i, d;
    local HProp p;

    for (i = 0; i < NumItems; i++)
    {
        d = ItemId[i] - from;
        if (ItemId[i] < 0 || d < 0 || d >= GS_SPAN || HasBit(d, bitsA, bitsB) || Taken(Kept.Item[i]))
            continue;
        ItemId[i] = -1;
        Kept.Item[i].Destroy();
    }
    // it lies there still, but we have taken it: they have not heard of it
    for (i = 0; i < ArrayCount(Mine); i++)
    {
        if (Left(Mine[i], 3) == "GP|")
            d = int(Mid(Mine[i], 3)) - from;
        else if (Left(Mine[i], 4) == "GX|#")
            d = int(Mid(Mine[i], 4)) - from;
        else
            continue;
        if (d >= 0 && d < GS_SPAN && HasBit(d, bitsA, bitsB) && Mgr.LinkHasRoom())
            Mgr.SendPeer(Mine[i]);
    }
    if (Mgr.bIsHost)
        return;
    if (from == 0)
        bSwept = true;
    if (!bLast || !bSwept)
        return;
    // what our save had lying about and the host has not named is gone there
    bSwept = false;
    foreach Mgr.DynamicActors(class'HProp', p)
        if (p.Group == 'CoopSaved' && KindOf(p) >= 0 && p.Owner == None && !Taken(p) && Slot(p) < 0)
            p.Destroy();
}

static function bool HasBit(int d, int bitsA, int bitsB)
{
    if (d < 32)
        return (bitsA & (1 << d)) != 0;
    return (bitsB & (1 << (d - 32))) != 0;
}

// We took the item with this number (the partner may not know it yet).
function bool TookIt(int id)
{
    local int i;

    for (i = 0; i < ArrayCount(Mine); i++)
        if (Mine[i] == ("GP|"$id) || Mine[i] == ("GX|#"$id))
            return true;
    return false;
}

// An item from a save we came back with that is the one they describe: one
// of the kind lies there, and is not shared yet. (In a heap: the nearest.)
function HProp LiesHere(out string parts[24])
{
    local HProp p, best;
    local vector L;

    if (int(parts[8]) != 0 || int(parts[9]) != 0 || int(parts[10]) != 0)
        return None;
    L = Place(parts[5], parts[6], parts[7]);
    foreach Mgr.RadiusActors(class'HProp', p, 60, L)
        if (string(KindOf(p)) == parts[4] && Slot(p) < 0 && !LevelsOwn(p) && !Taken(p) && (Kept.IsPlaced(p) || !bBaseDone)
            && (best == None || VSize(p.Location - L) < VSize(best.Location - L)))
            best = p;
    return best;
}

// We picked something up. (The partner ignores what is gone there already.)
function Took(string body)
{
    // (nothing of it waits: sent the usual way)
    if (MineSent == NumMine)
        MineSent++;
    Mine[NumMine % ArrayCount(Mine)] = body;
    NumMine++;
}

function AskGone()
{
    local HProp p;
    local string s;
    local int k;

    if (NumAsked == 0)
        AskedAt = Mgr.Level.TimeSeconds;
    foreach Mgr.DynamicActors(class'HProp', p)
    {
        // (what a vendor holds in his hand is made anew after each talk)
        if (!p.bPickupOnTouch || !LevelsOwn(p) || Taken(p) || p.Owner != None)
            continue;
        if (k++ < NumAsked)
            continue;
        s = s$p.Name$",";
        if (Len(s) > ASK_LEN)
            break;
    }
    // (what is collected meanwhile moves the others up: a few are asked twice)
    bAskedAll = Len(s) <= ASK_LEN;
    NumAsked = Max(0, k - 5);
    if (s == "" || NumAsks >= MAX_ASKS)
    {
        bAskedAll = true;
        return;
    }
    NumAsks++;
    Mgr.SendPeer("GI|"$s);
}

// Host: what of these is not here any more. One way through the map.
function TellGone(string s)
{
    local HProp p;
    local int i;

    s = ","$s;
    foreach Mgr.DynamicActors(class'HProp', p)
        if (p.bPickupOnTouch && LevelsOwn(p) && !Taken(p))
        {
            i = InStr(s, ","$p.Name$",");
            if (i >= 0)
                s = Left(s, i)$Mid(s, i + Len(string(p.Name)) + 1);
        }
    if (Len(s) > 1)
        Mgr.SendPeer("GN|"$s);
}

// Guest: these were collected before we came. Nobody gets them again.
function DropGone(string s)
{
    local HProp p;
    local int k;

    foreach Mgr.DynamicActors(class'HProp', p)
        if (p.bPickupOnTouch && LevelsOwn(p) && !Taken(p) && InStr(s, ","$p.Name$",") >= 0)
        {
            p.Destroy();
            k++;
        }
    Mgr.LogMsg("items: "$k$" collected before we came");
}

function bool PeerMessage(out string parts[24], int n)
{
    local int id, i;
    local vector L;

    if (parts[2] == "GI")
    {
        if (Mgr.bIsHost && Mgr.Level.TimeSeconds - AskedAt > ASK_AGAIN - 5)
        {
            AskedAt = Mgr.Level.TimeSeconds;
            NumAsks = 0;
        }
        // (a level without our marks, from an older save: no telling)
        if (n >= 4 && Mgr.bIsHost && Mgr.Player != None && ForLevel == Mgr.Level && bBaseDone && Together()
            && Mgr.Level.Group == 'CoopOwn' && NumAsks < MAX_ASKS && Len(parts[3]) < ASK_LEN + 80)
        {
            NumAsks++;
            TellGone(parts[3]);
        }
        return true;
    }
    if (parts[2] == "GN")
    {
        if (n >= 4 && !Mgr.bIsHost && Mgr.Player != None && ForLevel == Mgr.Level && NumTold < NumAsks)
        {
            NumTold++;
            DropGone(parts[3]);
        }
        return true;
    }

    if (parts[2] == "GA")
    {
        if (n >= 12 && Mgr.Player != None && ForLevel == Mgr.Level)
            Dropped(parts);
        return true;
    }
    if (parts[2] == "GX")
    {
        if (n >= 4 && Mgr.Player != None && ForLevel == Mgr.Level && Foes.PartnerHere())
            Gone(parts[3]);
        return true;
    }
    if (parts[2] == "GS")
    {
        id = int(parts[3]);
        if (n >= 7 && Mgr.Player != None && ForLevel == Mgr.Level && bBaseDone && Together() && !WeChoose()
            && CoopExtMain(Mgr.Ext).Session.SameWorld() && id >= 0 && id < 2 * GUEST_IDS && (!Mgr.bIsHost || id >= GUEST_IDS))
            PeerLying(id, int(parts[4]), int(parts[5]), parts[6] == "1");
        return true;
    }
    if (parts[2] == "GF")
    {
        if (n >= 11 && Mgr.Player != None && ForLevel == Mgr.Level && Together() && !WeChoose())
            PeerHop(parts);
        return true;
    }
    if (parts[2] != "GB" && parts[2] != "GL" && parts[2] != "GP")
        return false;
    if (n < 4 || Mgr.Player == None || ForLevel != Mgr.Level)
        return true;
    id = int(parts[3]);
    if (id < 0 || parts[3] != string(id))
        return true;
    if (parts[2] == "GB")
        Thrown(parts, n, id);
    else if (parts[2] == "GL")
    {
        i = SlotOfId(id);
        // (once, and only an item of theirs)
        if (n < 7 || i < 0 || bSettled[i] != 2)
            return true;
        bSettled[i] = 1;
        L = Place(parts[4], parts[5], parts[6]);
        if (!Taken(Kept.Item[i]) && (!Mgr.bIsHost || NearUs(L)))
            Kept.Item[i].SetLocation(L);
    }
    else
    {
        i = SlotOfId(id);
        // (from afar: they say so again when they hear that it still lies here)
        if (i < 0 || !Mgr.InHostsWorld() || (Mgr.bIsHost && !Taken(Kept.Item[i]) && !Match.OneDuel()
            && VSize(Kept.Item[i].Location - Mgr.RLoc) > Mgr.PICKUP_REACH))
            return true;
        if (!Taken(Kept.Item[i]))
            Mgr.TakeForPeer(Kept.Item[i]);
        ItemId[i] = -1;
    }
    return true;
}

// What both games call it: a shared one by its number, one of the level's own
// by its name. "": it is only here.
function string Called(HProp p)
{
    local int i;

    i = Slot(p);
    if (i >= 0 && ItemId[i] >= 0)
        return "#"$ItemId[i];
    if (i < 0 && LevelsOwn(p))
        return string(p.Name);
    return "";
}

function HProp FindCalled(string who)
{
    local HProp p;
    local int i;

    if (Left(who, 1) == "#")
    {
        i = SlotOfId(int(Mid(who, 1)));
        if (i >= 0)
            return Kept.Item[i];
        return None;
    }
    foreach Mgr.DynamicActors(class'HProp', p)
        if (string(p.Name) ~= who && LevelsOwn(p))
            return p;
    return None;
}

// Every frame. A gnome in our game that has picked something up has one more
// of it, and what it was after is gone.
function GnomeTick()
{
    local GNOME g;
    local int i, n;

    if (!bBaseDone || !Together())
        return;
    for (i = 0; i < Foes.NumFoes; i++)
    {
        if (Foes.FDrops[i] != 0)
            continue;
        g = GNOME(Kept.Foes[i]);
        if (g == None || g.bDeleteMe || !Foes.RanHere(i, true))
        {
            Wants[i] = "";
            continue;
        }
        n = g.iBeans + g.iPotions;
        if (n > Holds[i] && Wants[i] != "" && g.IsInState('statePickupTargetObject'))
        {
            Took("GX|"$Wants[i]);
            Mgr.SendPeer("GX|"$Wants[i]);
        }
        if (n != Holds[i] || !(g.IsInState('statePickupTargetObject') || g.IsInState('stateGotoTargetObject')))
            Wants[i] = "";
        Holds[i] = n;
        if (HProp(g.aTargetGoody) != None && !g.aTargetGoody.bDeleteMe)
            Wants[i] = Called(HProp(g.aTargetGoody));
    }
}

// The frogs of the level. bLead: ours jump out of the partner's way, too.
function ListFrogs(bool bLead)
{
    local ChocolateFrog f;
    local vector away;
    local int n;

    foreach Mgr.DynamicActors(class'ChocolateFrog', f)
    {
        if (Taken(f) || n >= ArrayCount(FrogAt))
            continue;
        if (n >= NumFrogs || Kept.Frogs[n] != f)
        {
            Kept.Frogs[n] = f;
            FrogAt[n] = f.Location;
            bHops[n] = byte(f.IsInState('stateJump'));
        }
        n++;
        if (!bLead || !Mgr.PartnerOnMap() || !f.IsInState('holdstill'))
            continue;
        away = (f.Location - Mgr.RLoc) * vect(1,1,0);
        if (VSize(Mgr.RVel * vect(1,1,0)) > 10 && Abs(f.Location.Z - Mgr.RLoc.Z) < SHY && VSize(away) < SHY && (Mgr.RVel Dot away) > 0)
            f.JumpToNewLoc(f.Location + Normal(away) * SHY * 0.5, true);
    }
    NumFrogs = n;
}

// Every frame: ours has just hopped (tell the partner), or the other game
// chooses and ours sits and croaks until its frog hops.
function FrogTick(float dt)
{
    local ChocolateFrog f;
    local bool bLed, bTell;
    local float t;
    local int i;

    bTell = Together() && bBaseDone;
    bLed = Together() && !WeChoose();
    for (i = 0; i < NumFrogs; i++)
    {
        f = Kept.Frogs[i];
        if (f == None || Taken(f))
            continue;
        if (f.IsInState('stateJump'))
        {
            if (bHops[i] != 0)
                continue;
            bHops[i] = 1;
            if (!bTell || bLed)
                continue;
            t = f.fJumpTime;
            if (f.JumpOutOfWayCount > 0)
                t *= 0.5;
            FrogHops(f, FrogAt[i], FrogAt[i] + f.Velocity * vect(1,1,0) * t, f.JumpOutOfWayCount > 0);
            continue;
        }
        bHops[i] = 0;
        FrogAt[i] = f.Location;
        if (f.IsInState('holdstill'))
        {
            if (!bLed)
                continue;
            f.GotoState('');
            f.LoopAnim('breath', 0.6, 0.2);
        }
        else if (f.IsInState('DropOffProp') || f.IsInState('BounceIntoPlace'))
            continue;
        else if (!bLed)
            f.GotoState('holdstill');
        else if (FRand() < 0.2 * dt)
            f.PlaySound(f.soundRibbit);
    }
}

// ... in the partner's: only what a gnome takes. One of the level's own also
// needs a gnome near that they run. For a thrown out one any gnome of theirs
// will do: ours may stand elsewhere (a scene), and theirs has it already.
function Gone(string who)
{
    local HProp p;
    local int i, k;

    p = FindCalled(who);
    if (p == None || Taken(p))
        return;
    k = KindOf(p);
    if (k != 9 && (k < 0 || k > 5))
        return;
    for (i = 0; i < Foes.NumFoes; i++)
        if (Foes.FDrops[i] == 0 && Foes.RanHere(i, false)
            && (Left(who, 1) == "#" || VSize(Foes.FoePlace(i) - p.Location) < GNOME_REACH))
        {
            p.Destroy();
            return;
        }
}

// We choose: our frog's hop goes to the partner.
function FrogHops(ChocolateFrog f, vector from, vector V, bool bAway)
{
    local string who;

    who = Called(f);
    if (who == "")
        return;
    Mgr.SendPeer("GF|"$who$"|"$int(from.X)$"|"$int(from.Y)$"|"$int(from.Z)
        $"|"$int(V.X)$"|"$int(V.Y)$"|"$int(V.Z)$"|"$int(bAway));
}

function PeerHop(out string parts[24])
{
    local ChocolateFrog f;
    local int i;
    local vector from, V;

    Hops = FMin(HOP_RATE, Hops + (Mgr.Level.TimeSeconds - HopsAt) * HOP_RATE);
    HopsAt = Mgr.Level.TimeSeconds;
    if (Hops < 1)
        return;
    Hops -= 1;
    f = ChocolateFrog(FindCalled(parts[3]));
    from = Place(parts[4], parts[5], parts[6]);
    V = Place(parts[7], parts[8], parts[9]);
    if (f == None || Taken(f) || VSize(V - from) > HOP_MAX || (Mgr.bIsHost && !NearUs(from)))
        return;
    i = Slot(f);
    if (i >= 0)
        bSettled[i] = 1;
    if (VSize(from - f.Location) > 10)
        f.SetLocation(from);
    f.DesiredRotation.Yaw = rotator(V - from).Yaw;
    if (parts[10] != "1")
        f.PlayAnim('hop2', 1.0, 0.05);
    f.JumpToNewLoc(V, parts[10] == "1");
}

static function vector Place(string x, string y, string z)
{
    local vector L;

    L.X = class'CoopManager'.static.PeerFloat(x, 1000000);
    L.Y = class'CoopManager'.static.PeerFloat(y, 1000000);
    L.Z = class'CoopManager'.static.PeerFloat(z, 1000000);
    return L;
}

function bool NearUs(vector L)
{
    return VSize(L - Mgr.Player.Location) <= NEAR_PLAYER
        || (Mgr.Puppet != None && VSize(L - Mgr.Puppet.Location) <= NEAR_PLAYER);
}

// The partner's game threw out an item: the same one here.
function Thrown(out string parts[24], int n, int id)
{
    local HProp p;
    local int i;

    if (WeChoose() || n < 12 || (!Foes.PartnerHere() && !Match.OneDuel()) || SlotOfId(id) >= 0 || TookIt(id) || FreeSlot() < 0)
        return;
    if (Mgr.bIsHost && (id < GUEST_IDS || DuelItems >= DUEL_ITEMS || int(parts[4]) >= DUEL_KINDS))
        return;
    if (!Mgr.bIsHost)
        p = LiesHere(parts);
    if (p == None)
        p = Make(parts);
    if (p == None)
        return;
    DuelItems++;
    i = AddItem(p, id);
    if (i >= 0)
        bSettled[i] = 2;
}

// An enemy the guest runs dropped something (host only): what such an enemy
// can drop, near it, and no more than it can carry.
function Dropped(out string parts[24])
{
    local int i;
    local vector L;
    local HProp p;

    if (!Mgr.bIsHost || !Foes.PartnerHere() || FreeSlot() < 0)
        return;
    i = Foes.FindFoe(parts[3]);
    if (i < 0 || !Foes.RanHere(i, false) || parts[4] != string(int(parts[4])) || !Drops(i, int(parts[4])))
        return;
    L = Place(parts[5], parts[6], parts[7]);
    if (VSize(L - Foes.FoePlace(i)) > DROP_REACH * 2)
        return;
    if (!Foes.TakeDrop(i))
        return;
    p = Make(parts);
    if (p == None)
        return;
    Announce(p, KindOf(p));
}

// An item as the partner describes it (parts 4 to 11), None: refused.
function HProp Make(out string parts[24])
{
    local int k, s, oldSkin;
    local bool oldInit;
    local vector L, V;
    local class<HProp> c;
    local class<Jellybean> b;
    local HProp p;

    Tokens = FMin(ITEM_BURST, Tokens + (Mgr.Level.TimeSeconds - TokensAt) * ITEM_RATE);
    TokensAt = Mgr.Level.TimeSeconds;
    if (Tokens < 1)
        return None;
    Tokens -= 1;
    k = int(parts[4]);
    if (k < 0 || parts[4] != string(k))
        return None;
    c = Kind(k);
    if (k > CARDS)
        c = CardOf(k - CARDS);
    if (c == None)
        return None;
    L = Place(parts[5], parts[6], parts[7]);
    // (the host tells of all that lies about)
    if (Mgr.bIsHost && !NearUs(L))
        return None;
    V.X = class'CoopManager'.static.PeerFloat(parts[8], 2000);
    V.Y = class'CoopManager'.static.PeerFloat(parts[9], 2000);
    V.Z = class'CoopManager'.static.PeerFloat(parts[10], 2000);
    s = Clamp(int(parts[11]), 0, 16);
    b = class<Jellybean>(c);
    // a bean chooses its colour as it appears: it takes the host's
    if (b != None)
    {
        oldSkin = b.default.iSkinTexture;
        oldInit = b.default.bInitialized;
        b.default.iSkinTexture = s;
        b.default.bInitialized = true;
    }
    p = Mgr.Spawn(c, , , L, , true);
    if (b != None)
    {
        b.default.iSkinTexture = oldSkin;
        b.default.bInitialized = oldInit;
    }
    if (p == None)
        return None;
    p.Velocity = V;
    p.Group = 'CoopThrown';
    return p;
}

// The game's own wizard card with this number.
function class<HProp> CardOf(int n)
{
    local StatusItemWizardCards l;

    l = CoopExtMain(Mgr.Ext).Progress.ListOf(n);
    if (l == None)
        return None;
    return class<HProp>(l.GetCardClassFromId(n));
}
