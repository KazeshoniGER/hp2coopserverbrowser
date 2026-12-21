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
// Items placed in the level are the same in both games anyway; they are
// synced by name (CoopManager PICK).
//
// From the partner only: a number from our own list of items (never a class
// name), a colour from the game's own 17, a place near one of the players,
// at most ITEM_RATE a second and 256 at once. Nothing else is spawned.
//================================================================================

class CoopExtGoodies extends Object;

const NUM_KINDS = 9;
const SCAN_EVERY = 0.1;
const ITEM_RATE = 30.0;
const ITEM_BURST = 60.0;
const NEAR_PLAYER = 4000.0;   // an item of the partner's far from both players is not taken
const DROP_REACH = 400.0;     // an enemy's drop is this near it
const ROB_REACH = 200.0;      // a gnome this near the player may be robbing it
const SETTLE_MAX = 5.0;       // the host sends where an item lies after this at the latest

var CoopManager Mgr;
var CoopKeep Kept;
var CoopExtFoes Foes;
var LevelInfo ForLevel;

var int ItemId[256];
var float ItemAt[256];
var byte bSettled[256];
var int NumItems, ItemHint, NextId;
var bool bBaseDone;
var bool bRoom;               // every item of the level's own is known
var float ScanAt, Tokens, TokensAt;

function Init(CoopManager m, CoopExtFoes f)
{
    Mgr = m;
    Foes = f;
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
    }
    return None;
}

static function int KindOf(Actor a)
{
    local class c;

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
        return i;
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

    if (Mgr.Player == None)
        return;
    if (ForLevel != Mgr.Level)
    {
        ForLevel = Mgr.Level;
        Kept.ClearPlaced();
        for (i = 0; i < ArrayCount(Kept.Item); i++)
            Kept.Item[i] = None;
        NumItems = 0;
        bRoom = true;
        bBaseDone = false;
        ScanAt = 0;
    }
    if (Mgr.Level.TimeSeconds < ScanAt)
        return;
    ScanAt = Mgr.Level.TimeSeconds + SCAN_EVERY;

    foreach Mgr.DynamicActors(class'HProp', p)
    {
        k = KindOf(p);
        if (k < 0 || p.bDeleteMe || Kept.NextPlaced(p) || NextItem(p) || Slot(p) >= 0 || Kept.IsPlaced(p))
            continue;
        // what is here at the start is the level's own
        if (!bBaseDone || !Foes.bPartnerHere || Mgr.InCutscene())
        {
            bRoom = Kept.AddPlaced(p) && bRoom;
            continue;
        }
        // on its way to the player or into the cauldron, or a vendor's
        // (what the guest's own game threw out goes even while it flies)
        if (p.Owner != None || p.IsInState('DropOffProp') || (Mgr.bIsHost && Taken(p)))
            continue;
        if (Mgr.bIsHost)
            Announce(p, k);
        else if (bRoom)
        {
            // the host's game throws out the items for both
            i = DroppedBy(p, k);
            if (i >= 0)
                Mgr.SendPeer("GA|"$Foes.FName[i]$"|"$Describe(p, k));
            p.Destroy();
        }
    }
    bBaseDone = true;

    // the host: where each item came to rest
    if (!Mgr.bIsHost)
        return;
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

static function string Describe(HProp p, int k)
{
    return k$"|"$int(p.Location.X)$"|"$int(p.Location.Y)$"|"$int(p.Location.Z)
        $"|"$int(p.Velocity.X)$"|"$int(p.Velocity.Y)$"|"$int(p.Velocity.Z)$"|"$Skin(p);
}

// The host: from now on this item is the same one in both games.
function Announce(HProp p, int k)
{
    local int i;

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
        if (Foes.FDrops[i] != k || !Foes.RanHere(i, true) || VSize(Foes.FoePlace(i) - p.Location) > DROP_REACH)
            continue;
        // a thrown gnome was still flying when we last looked
        slack = 0;
        if (!Foes.Alive(i))
            slack = 120;
        // bark falls only once, from a defeated one: it may lie there already
        if (k == 8 && !Foes.Alive(i))
            slack = DROP_REACH;
        if (Above(p.Location, Foes.FoePlace(i), Foes.FHeight[i], slack)
            || (k == 0 && VSize(Foes.FoePlace(i) - Mgr.Player.Location) < ROB_REACH && Above(p.Location, Mgr.Player.Location, Mgr.Player.CollisionHeight, 0)))
            return i;
    }
    return -1;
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
    return KindOf(p) >= 0 && bBaseDone && bRoom && ForLevel == Mgr.Level && Foes.bPartnerHere && !Mgr.InCutscene()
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
        // the guest's own copy: Tick takes it away, the host's comes
        if (!Mgr.bIsHost)
            return true;
        Announce(p, KindOf(p));
        i = Slot(p);
    }
    if (i < 0)
        return false;
    // it stays in the list until it is gone: it counts only when it has
    // reached the corner of the screen
    if (ItemId[i] >= 0)
        Mgr.SendPeer("GP|"$ItemId[i]);
    ItemId[i] = -1;
    return true;
}

// p is one of the shared items (a pickup by name never stands for it).
function bool Shared(HProp p)
{
    return Slot(p) >= 0;
}

function bool PeerMessage(out string parts[24], int n)
{
    local int id, i;

    if (parts[2] == "GA")
    {
        if (n >= 12 && Mgr.Player != None && ForLevel == Mgr.Level)
            Dropped(parts);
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
        if (n >= 7 && i >= 0 && !Mgr.bIsHost && !Taken(Kept.Item[i]))
            Kept.Item[i].SetLocation(Place(parts[4], parts[5], parts[6]));
    }
    else
    {
        i = SlotOfId(id);
        if (i < 0)
            return true;
        if (!Taken(Kept.Item[i]))
        {
            Mgr.bApplyingRemote = true;
            Kept.Item[i].DoPickupProp();
            Mgr.bApplyingRemote = false;
        }
        ItemId[i] = -1;
    }
    return true;
}

static function vector Place(string x, string y, string z)
{
    local vector L;

    L.X = class'CoopManager'.static.PeerFloat(x, 1000000);
    L.Y = class'CoopManager'.static.PeerFloat(y, 1000000);
    L.Z = class'CoopManager'.static.PeerFloat(z, 1000000);
    return L;
}

// The host's game threw out an item: the same one here (guest only).
function Thrown(out string parts[24], int n, int id)
{
    local HProp p;

    if (Mgr.bIsHost || n < 12 || !Foes.PartnerHere() || SlotOfId(id) >= 0 || FreeSlot() < 0)
        return;
    p = Make(parts);
    if (p != None)
        AddItem(p, id);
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
    if (i < 0 || !Foes.RanHere(i, false) || parts[4] != string(Foes.FDrops[i]))
        return;
    L = Place(parts[5], parts[6], parts[7]);
    if (VSize(L - Foes.FoePlace(i)) > DROP_REACH * 2)
        return;
    if (!Foes.TakeDrop(i))
        return;
    p = Make(parts);
    if (p == None)
        return;
    Announce(p, Foes.FDrops[i]);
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
    if (k < 0 || k >= NUM_KINDS || parts[4] != string(k))
        return None;
    L = Place(parts[5], parts[6], parts[7]);
    if (VSize(L - Mgr.Player.Location) > NEAR_PLAYER
        && (Mgr.Puppet == None || VSize(L - Mgr.Puppet.Location) > NEAR_PLAYER))
        return None;
    V.X = class'CoopManager'.static.PeerFloat(parts[8], 2000);
    V.Y = class'CoopManager'.static.PeerFloat(parts[9], 2000);
    V.Z = class'CoopManager'.static.PeerFloat(parts[10], 2000);
    s = Clamp(int(parts[11]), 0, 16);
    c = Kind(k);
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
    if (p != None)
        p.Velocity = V;
    return p;
}
