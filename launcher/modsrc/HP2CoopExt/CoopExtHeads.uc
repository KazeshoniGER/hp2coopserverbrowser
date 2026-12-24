//================================================================================
// CoopExtHeads - a Horklump's head that somebody picks up, carries and throws.
//
// Both games have the head (CoopExtShots), known by the name of its Horklump.
// Whoever takes it - a player, or a gnome run by that game - says so (EH): in
// the other game it is in the hand of the partner's figure or of the gnome's
// copy, flies along and bursts at the same place. The burst knocks over what
// stands there in both games; each enemy counts in the game that runs it.
//
// EH|Horklump|0|place|speed   dropped, anybody may take it
// EH|Horklump|1|gnome         taken ("": by the player)
// EH|Horklump|2|place|speed   thrown
// EH|Horklump|3|place|1       burst there (0: gone without a burst)
// EH|Horklump|4|place|speed   the partner is back: it lies here in the host's game
//
// Both take it at the same moment: the host has it. From the partner only: a
// head that is here, a hand near it, places and speeds in range.
//================================================================================

class CoopExtHeads extends Object;

const GROUP_ID = "CoopH_";
const TAKE_REACH = 600.0;
const FLY_REACH = 4000.0;     // a thrown one bursts this near to where it was
const SAME_PLACE = 30.0;
const SAY_AGAIN = 2.0;        // (their game may have let it go while ours stood still)
const FLY_TIME = 8.0;         // nothing heard of it for so long: it lies here
const CLOUD_REACH = 100.0;    // (ThrownPoisonCloud: its radius four times)
const RATE = 10.0;
const BURST = 70.0;           // (all of them when the partner is back)

const FREE = 0;
const OURS = 1;               // in our game somebody has it or threw it
const THEIRS = 2;

var CoopManager Mgr;
var CoopKeep Kept;
var CoopExtFoes Foes;
var CoopExtShots Shots;
var LevelInfo ForLevel;
var string HName[32];
var byte Mode[32];
var byte bThrown[32];
var byte bTold[32];           // the partner has heard where it is
var byte bBursts[32];         // the partner's has burst (2) or is gone (1): Tick does it
var string Holder[32];        // the gnome that has it, "" a player
var vector HLoc[32];
var float ThrownAt[32];
var float SaidAt[32];
var byte bUnheard[32];        // came while the partner was away: they may know nothing of it
var float Tokens, TokensAt;

function LinkReset()
{
    local int i;

    for (i = 0; i < ArrayCount(HName); i++)
        bTold[i] = 0;
}

// The heads of a loaded save know their names.
function Build()
{
    local HorklumpsHead h;
    local string s;
    local int i;

    ForLevel = Mgr.Level;
    Tokens = BURST;
    TokensAt = 0;
    for (i = 0; i < ArrayCount(HName); i++)
    {
        HName[i] = "";
        Kept.Heads[i] = None;
    }
    foreach Mgr.AllActors(class'HorklumpsHead', h)
    {
        s = string(h.Group);
        if (h.bDeleteMe || !HasName(h))
            continue;
        Add(h, Mid(s, Len(GROUP_ID)));
        i = Find(Mid(s, Len(GROUP_ID)));
        if (i >= 0)
            bUnheard[i] = 0;    // (their save has it, too)
        // (it was in the partner's hand)
        if (h.Owner != Mgr.Player && GNOME(h.Owner) == None && !h.bObjectCanBePickedUp && !h.IsInState('stateBeingThrown'))
            Release(h, h.Location, vect(0,0,0));
    }
}

static function bool HasName(HorklumpsHead h)
{
    return Left(string(h.Group), Len(GROUP_ID)) == GROUP_ID;
}

function Add(HorklumpsHead h, string foe)
{
    local int i, k;

    if (h == None || foe == "" || Find(foe) >= 0)
        return;
    for (i = 0; i < ArrayCount(HName); i++)
        if (HName[i] == "")
            break;
    // (the partner has not heard yet that this one is gone: a cloud bursts one
    // head and makes the next in the same moment)
    // (best one that came while they were away)
    if (i == ArrayCount(HName))
    {
        for (k = 0; k < ArrayCount(HName); k++)
            if ((Kept.Heads[k] == None || Kept.Heads[k].bDeleteMe) && (i == ArrayCount(HName) || bUnheard[k] > bUnheard[i]))
                i = k;
        if (i == ArrayCount(HName))
            return;
    }
    Kept.Heads[i] = h;
    class'CoopExtSpawns'.static.SetMark(h, GROUP_ID$foe);
    HName[i] = foe;
    Mode[i] = FREE;
    bThrown[i] = 0;
    bTold[i] = 0;
    bBursts[i] = 0;
    Holder[i] = "";
    HLoc[i] = h.Location;
    bUnheard[i] = byte(!Foes.bPartnerHere);
}

function int Find(string foe)
{
    local int i;

    for (i = 0; i < ArrayCount(HName); i++)
        if (HName[i] != "" && HName[i] == foe)
            return i;
    return -1;
}

// Somebody in our game has it. who: the gnome, "" our player.
function bool Taken(HorklumpsHead h, out string who)
{
    local int i;

    who = "";
    if (Foes.Carries(h))
        return true;
    if (GNOME(h.Owner) == None)
        return false;
    for (i = 0; i < Foes.NumFoes; i++)
        if (Kept.Foes[i] == h.Owner)
        {
            who = Foes.FName[i];
            return Foes.bMine[i] != 0;
        }
    return false;
}

function Say(int i, string what)
{
    if (Foes.bPartnerHere)
        Mgr.SendPeer("EH|"$HName[i]$"|"$what);
}

function string PlaceText(HorklumpsHead h)
{
    return class'CoopExtWorld'.static.VecText(h.Location)$"|"$class'CoopExtWorld'.static.VecText(h.Velocity);
}

function Tick(float dt)
{
    local int i;
    local HorklumpsHead h;
    local string who;

    if (Mgr.Player == None)
        return;
    if (ForLevel != Mgr.Level)
        Build();
    for (i = 0; i < ArrayCount(HName); i++)
    {
        if (HName[i] == "")
            continue;
        h = Kept.Heads[i];
        if (!Foes.bPartnerHere)
            bTold[i] = 0;
        else if (h != None && !h.bDeleteMe)
            bUnheard[i] = 0;
        if (h == None || h.bDeleteMe)
        {
            if (Mode[i] != THEIRS && !Foes.bPartnerHere)
            {
                bThrown[i] = 0;     // (told when they are back, too late for a burst)
                continue;
            }
            if (Mode[i] != THEIRS)
                Say(i, "3|"$class'CoopExtWorld'.static.VecText(HLoc[i])$"|"$bThrown[i]);
            HName[i] = "";
            continue;
        }
        if (Mode[i] == THEIRS)
        {
            if (bBursts[i] != 0)
                Finish(i, h);
            else if (!Foes.PartnerHere() || (bThrown[i] != 0 && Mgr.Level.TimeSeconds - ThrownAt[i] > FLY_TIME))
            {
                Mode[i] = FREE;
                Release(h, h.Location, vect(0,0,0));
            }
            else if (bThrown[i] == 0)
                InHand(i, h);
            continue;
        }
        HLoc[i] = h.Location;
        if (Mgr.bIsHost && bTold[i] == 0 && Foes.bPartnerHere)
        {
            Say(i, "4|"$PlaceText(h));
            bTold[i] = byte(Mode[i] == FREE || bThrown[i] != 0);   // (in a hand: said below)
        }
        if (Taken(h, who))
        {
            if (Mode[i] == FREE || bTold[i] == 0 || Mgr.Level.TimeSeconds > SaidAt[i] + SAY_AGAIN)
            {
                SaidAt[i] = Mgr.Level.TimeSeconds;
                Mode[i] = OURS;
                bThrown[i] = 0;
                Holder[i] = who;
                bTold[i] = byte(Foes.bPartnerHere);
                Say(i, "1|"$who);
            }
        }
        else if (Mode[i] == OURS && bThrown[i] == 0)
        {
            if (h.IsInState('stateBeingThrown'))
            {
                bThrown[i] = 1;
                Say(i, "2|"$PlaceText(h));
            }
            else
            {
                Mode[i] = FREE;
                Say(i, "0|"$PlaceText(h));
            }
        }
    }
}

// Where the partner's figure or the gnome's copy has it.
function InHand(int i, HorklumpsHead h)
{
    local int g;

    if (Holder[i] == "")
    {
        if (Mgr.Puppet == None)
            return;
        Mgr.Puppet.CarriesAt = Mgr.Level.TimeSeconds;
        h.SetLocation(Mgr.Puppet.HandPlace());
        return;
    }
    g = Foes.FindFoe(Holder[i]);
    if (Foes.Alive(g))
        h.SetLocation(Kept.Foes[g].BonePos('GNOME R Hand'));
}

function Finish(int i, HorklumpsHead h)
{
    local bool bBurst;

    bBurst = bBursts[i] == 2;
    HName[i] = "";
    if (!bBurst)
    {
        h.Destroy();
        return;
    }
    h.SetLocation(HLoc[i]);
    // (the game's cloud hurts its player wherever they are: that was the one
    // who threw it, here only who stands in it)
    class'ThrownPoisonCloud'.default.bCanBeTouched = VSize(HLoc[i] - Mgr.Player.Location) < CLOUD_REACH + Mgr.Player.CollisionRadius;
    h.ShootPoison();
    class'ThrownPoisonCloud'.default.bCanBeTouched = true;
}

// The partner's: nobody here can take it, and it does not burst by itself.
function Hold(HorklumpsHead h)
{
    h.GotoState('');
    h.SetPhysics(PHYS_None);
    h.Velocity = vect(0,0,0);
    h.SetCollision(false, false, false);
    h.bCollideWorld = false;
    h.bObjectCanBePickedUp = false;
    h.SetOwner(Mgr.Puppet);     // (a gnome looks only for what is nobody's)
    h.Disable('Landed');
    h.Disable('HitWall');
}

function Release(HorklumpsHead h, vector L, vector V)
{
    h.SetOwner(None);
    h.SetCollision(h.default.bCollideActors, h.default.bBlockActors, h.default.bBlockPlayers);
    h.bCollideWorld = h.default.bCollideWorld;
    h.SetLocation(L);
    h.bObjectCanBePickedUp = true;
    h.Enable('Landed');
    h.Enable('HitWall');
    h.bFalling = false;
    h.GotoState('fallOver');
    h.SetPhysics(PHYS_Falling);
    h.Velocity = V;
}

// Out of the hand of whoever has it in our game.
function LetGo(HorklumpsHead h)
{
    if (GNOME(h.Owner) != None && GNOME(h.Owner).aHolding == h)
        GNOME(h.Owner).DropHorklumpHead();
    else
        Foes.LetGo(h);
}

function bool PeerMessage(out string parts[24], int n)
{
    local int i, g;
    local HorklumpsHead h;
    local vector L, V;

    if (parts[2] != "EH")
        return false;
    if (n < 5)
        return true;
    if (n < 6)
        parts[5] = "";
    if (Mgr.Player == None || ForLevel != Mgr.Level || !Foes.PartnerHere())
        return true;
    Tokens = FMin(BURST, Tokens + (Mgr.Level.TimeSeconds - TokensAt) * RATE);
    TokensAt = Mgr.Level.TimeSeconds;
    if (Tokens < 1)
        return true;
    Tokens -= 1;
    i = Find(parts[3]);
    if (i < 0 && parts[4] == "4" && !Mgr.bIsHost && class'CoopExtWorld'.static.ParseVec(parts[5], L))
    {
        Add(Shots.NewHead(parts[3], L), parts[3]);
        return true;
    }
    if (i < 0 || bBursts[i] != 0)
        return true;
    h = Kept.Heads[i];
    if (h == None || h.bDeleteMe)
        return true;
    if (parts[4] == "1")
    {
        // (our own word is on its way: the guest gives way)
        if (Mode[i] == OURS && Mgr.bIsHost)
            return true;
        if (Mode[i] == THEIRS && bThrown[i] == 0 && Holder[i] == parts[5])
            return true;        // (known)
        if (parts[5] != "")
        {
            g = Foes.FindFoe(parts[5]);
            if (!Foes.Alive(g) || GNOME(Kept.Foes[g]) == None || Foes.bMine[g] != 0
                || VSize(h.Location - Foes.FoePlace(g)) > TAKE_REACH)
                return true;
        }
        else if (Mgr.bIsHost && !CoopExtMain(Mgr.Ext).World.GuestNear(h.Location, TAKE_REACH))
        {
            Say(i, "0|"$PlaceText(h));
            return true;
        }
        if (Mode[i] == OURS)
            LetGo(h);
        Mode[i] = THEIRS;
        bThrown[i] = 0;
        Holder[i] = parts[5];
        Hold(h);
        return true;
    }
    if (n < 7 || !class'CoopExtWorld'.static.ParseVec(parts[5], L) || (Mgr.bIsHost && VSize(L - h.Location) > FLY_REACH))
        return true;
    if (parts[4] == "3")
    {
        // (FREE: they took it while we heard nothing of them)
        if (Mode[i] == OURS || (Mode[i] == FREE && Mgr.bIsHost && !CoopExtMain(Mgr.Ext).World.GuestNear(L, FLY_REACH)))
            return true;
        Mode[i] = THEIRS;
        HLoc[i] = L;
        bBursts[i] = 1 + byte(parts[6] == "1");
        return true;
    }
    if (!class'CoopExtWorld'.static.ParseVec(parts[6], V))
        return true;
    if (VSize(V) > 3000)
        V = Normal(V) * 3000;
    if (parts[4] == "4")
    {
        if (Mode[i] == FREE && !Mgr.bIsHost && VSize(L - h.Location) > SAME_PLACE)
            Release(h, L, V);
    }
    else if (parts[4] == "0")
    {
        if (Mode[i] == OURS && !Mgr.bIsHost)
            LetGo(h);           // (the host did not let us have it)
        else if (Mode[i] != THEIRS)
            return true;
        Mode[i] = FREE;
        Release(h, L, V);
    }
    else if (parts[4] == "2" && Mode[i] == THEIRS && bThrown[i] == 0)
    {
        // (thrown from where they stand, not across the map)
        if (Mgr.bIsHost && Holder[i] == "" && !CoopExtMain(Mgr.Ext).World.GuestNear(L, TAKE_REACH))
            L = h.Location;
        bThrown[i] = 1;
        ThrownAt[i] = Mgr.Level.TimeSeconds;
        h.SetLocation(L);
        h.bCollideWorld = true;
        h.SetPhysics(PHYS_Falling);
        h.Velocity = V;
    }
    return true;
}

defaultproperties
{
}
