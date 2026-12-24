//================================================================================
// CoopExtCheck - compares both games while they run (tests only: the
// launcher's -net-fault and -sync-check switch it on, players never have it).
//
// The host tells the guest, a few at a time, how each object of the map is
// (CHK) and how many objects of each class there are (CHN), plus the story
// and the counters (CHG). The guest compares. Something that differs twice in
// a row, a full round apart, is not just late: it goes to the log. So the log
// shows what is not the same in both games, by class. It changes nothing.
//================================================================================

class CoopExtCheck extends Object
    config(HP2Coop);

const MAX_OBJ = 1200;
const SEND_EVERY = 0.2;
const PER_SEND = 14;
const COUNT_EVERY = 10.0;
const MAX_KINDS = 96;
const NEAR = 96.0;            // places this near count as the same
const LOG_MAX = 200;          // differences logged per level

var config bool bOn;
var config int SlowFps;       // slows our game down to about this (0: off)
var int Burn;
var config bool bBreakLink;   // start the link over after 25 s, silence after 40 s
var int Broke;

var CoopManager Mgr;
var CoopKeep Kept;
var LevelInfo ForLevel;
var string OName[1200];
var byte bBad[1200];          // guest: differed at the last look (2: logged)
var int NumObj, NextObj;
var float SendAt, CountAt;
var string Kind[96];          // objects that appeared during play, by class
var int KindNum[96];
var byte bKindBad[96];
var int NumKinds;
var int Looked, Differ, Logged;
var bool bGlobBad;
var int Frames;
var float FrameTime, WorstFrame;

function Init(CoopManager m)
{
    Mgr = m;
}

function LevelReset()
{
    local int i;

    ForLevel = None;
    for (i = 0; i < NumObj; i++)
        Kept.SetObj(i, None);
    NumObj = 0;
}

function bool Watched(Actor a)
{
    if (a == Mgr.Player || a.IsA('CoopPuppet') || a.IsA('Weapon'))
        return false;
    return a.IsA('Mover') || a.IsA('Triggers')
        || (HProp(a) != None && !class'CoopExtGoodies'.static.LeftHere(HProp(a)))   // (those have a number, not a name)
        || a.IsA('HChar');
}

// An arm of a Tentacula is numbered by the engine, not alike in both games.
function string NameOf(Actor a)
{
    local Tentacula t;
    local int k;

    if (TentaculaLimb(a) != None)
        foreach Mgr.AllActors(class'Tentacula', t)
            for (k = 0; k < ArrayCount(t.limbs); k++)
                if (t.limbs[k] == a)
                    return t.Name$"-arm"$k;
    return string(a.Name);
}

function Build()
{
    local Actor a;

    LevelReset();
    ForLevel = Mgr.Level;
    foreach Mgr.AllActors(class'Actor', a)
    {
        if (NumObj >= MAX_OBJ)
            break;
        if (!Watched(a))
            continue;
        Kept.SetObj(NumObj, a);
        OName[NumObj] = NameOf(a);
        bBad[NumObj] = 0;
        NumObj++;
    }
    NextObj = 0;
    NumKinds = 0;
    Looked = 0;
    Differ = 0;
    Logged = 0;
    bGlobBad = false;
    Mgr.LogMsg("CHECK on: "$NumObj$" objects");
}

function bool Here()
{
    return Mgr.PartnerOnMap() && !Mgr.InCutscene();
}

function Tick(float dt)
{
    local float now;
    local Actor a;
    local int n;

    if (!bOn || Mgr.Player == None)
        return;
    SlowDown(dt);
    if (bBreakLink && Mgr.bConnected && Broke < 2 && Mgr.Level.TimeSeconds > 25.0 + 15.0 * Broke)
    {
        Broke++;
        if (Broke == 1)
            Mgr.Link.Resync("test");
        else
            Mgr.Link.GoSilent();
    }
    if (ForLevel != Mgr.Level)
        Build();
    Frames++;
    FrameTime += dt;
    WorstFrame = FMax(WorstFrame, dt);
    now = Mgr.Level.TimeSeconds;
    if (now >= CountAt || CountAt > now + COUNT_EVERY)
    {
        CountAt = now + COUNT_EVERY;
        foreach Mgr.DynamicActors(class'Actor', a)
            n++;
        Mgr.LogMsg("CHECK looked="$Looked$" differ="$Differ$" fps="$int(Frames / FMax(FrameTime, 0.001))
            $" worst="$int(WorstFrame * 1000)$"ms actors="$n);
        Frames = 0;
        FrameTime = 0;
        WorstFrame = 0;
        if (Here())
        {
            CountKinds();
            if (Mgr.bIsHost)
            {
                SendKinds();
                Mgr.SendStream("CHG", "CHG|"$Globals());
            }
        }
    }
    if (Mgr.bIsHost && Here() && (now >= SendAt || SendAt > now + SEND_EVERY))
    {
        SendAt = now + SEND_EVERY;
        SendObjects();
    }
}

// Wastes time until a frame takes as long as in a slow game.
function SlowDown(float dt)
{
    local int i;
    local float x;

    if (SlowFps <= 0)
        return;
    if (dt < 1.0 / SlowFps)
        Burn = Min(Burn + 2000, 2000000);
    else
        Burn = Max(Burn - 2000, 0);
    for (i = 0; i < Burn; i++)
        x += 1.0;
}

function string Globals()
{
    local string s;
    local StatusManager sm;

    s = Mgr.Player.CurrentGameState$","$Mgr.Level.Game.Difficulty;
    sm = Mgr.Player.managerStatus;
    if (sm != None)
        s = s$",G"$sm.GetStatusItem(class'StatusGroupHousePoints', class'StatusItemGryffindorPts').nCount
            $",B"$sm.GetStatusItem(class'StatusGroupJellybeans', class'StatusItemJellybeans').nCount
            $",W"$sm.GetStatusItem(class'StatusGroupPotionIngr', class'StatusItemWiggenBark').nCount
            $",C"$sm.GetStatusItem(class'StatusGroupWizardCards', class'StatusItemBronzeCards').nCount
            $"+"$sm.GetStatusItem(class'StatusGroupWizardCards', class'StatusItemSilverCards').nCount
            $",H"$sm.GetHealthPotentialCount()
            $",S"$CoopExtMain(Mgr.Ext).Progress.OwnSpells();
    return s;
}

// gone, or: hidden, collides, state number, place
function string ValueOf(int i)
{
    local Actor a;
    local int st;

    a = Kept.ObjAt(i);
    if (a == None || a.bDeleteMe)
        return "x";
    if (Mover(a) != None)
        st = Mover(a).KeyNum;
    else if (HChar(a) != None)
        st = HChar(a).Health;
    return int(a.bHidden)$","$int(a.bCollideActors)$","$st$","$int(a.Location.X)$","$int(a.Location.Y)$","$int(a.Location.Z);
}

function SendObjects()
{
    local string s;
    local int k;

    if (NumObj == 0)
        return;
    for (k = 0; k < PER_SEND && k < NumObj; k++)
    {
        s = s$OName[NextObj]$":"$ValueOf(NextObj)$";";
        NextObj = (NextObj + 1) % NumObj;
        Looked++;
    }
    Mgr.SendStream("CHK", "CHK|"$s);
}

// Things that were not there at the start, by class.
function CountKinds()
{
    local Actor a;
    local int i;
    local string c;

    for (i = 0; i < NumKinds; i++)
        KindNum[i] = 0;
    foreach Mgr.DynamicActors(class'Actor', a)
    {
        if (!Watched(a) || a.bDeleteMe)
            continue;
        c = string(a.Class.Name);
        for (i = 0; i < NumKinds; i++)
            if (Kind[i] == c)
                break;
        if (i == NumKinds)
        {
            if (NumKinds >= MAX_KINDS)
                continue;
            Kind[NumKinds] = c;
            KindNum[NumKinds] = 0;
            bKindBad[NumKinds] = 0;
            NumKinds++;
        }
        KindNum[i]++;
    }
}

function SendKinds()
{
    local string s;
    local int i, part;

    for (i = 0; i < NumKinds; i++)
    {
        s = s$Kind[i]$":"$KindNum[i]$";";
        if (Len(s) > 600 || i == NumKinds - 1)
        {
            Mgr.SendStream("CHN"$part, "CHN|"$s);
            part++;
            s = "";
        }
    }
}

function string Cut(out string s, string delim)
{
    local int i;
    local string r;

    i = InStr(s, delim);
    if (i < 0)
    {
        r = s;
        s = "";
        return r;
    }
    r = Left(s, i);
    s = Mid(s, i + 1);
    return r;
}

function bool PeerMessage(out string parts[24], int n)
{
    if (parts[2] != "CHK" && parts[2] != "CHN" && parts[2] != "CHG")
        return false;
    if (!bOn || Mgr.bIsHost || n < 4 || ForLevel != Mgr.Level || !Here())
        return true;
    if (parts[2] == "CHK")
        CompareObjects(parts[3]);
    else if (parts[2] == "CHN")
        CompareKinds(parts[3]);
    else
        CompareGlobals(parts[3]);
    return true;
}

function Report(string what, string theirs, string ours)
{
    Differ++;
    if (Logged++ < LOG_MAX)
        Mgr.LogMsg("CHECK DIFF "$what$" host="$theirs$" ours="$ours);
}

function CompareObjects(string s)
{
    local int i, k;
    local string one, id, ours;
    local bool bSame;

    while (s != "" && k < 40)
    {
        k++;
        one = Cut(s, ";");
        id = Cut(one, ":");
        // both lists are in the same order: it is mostly the next one
        for (i = 0; i < NumObj; i++)
        {
            NextObj = (NextObj + 1) % NumObj;
            if (OName[NextObj] == id)
                break;
        }
        if (i == NumObj)
        {
            // (made later, or by the host only: counted by class)
            if (id != "" && Left(id, 6) != "Spider")
                Report("not on our map: "$id, one, "-");
            continue;
        }
        i = NextObj;
        Looked++;
        ours = ValueOf(i);
        bSame = SameValue(one, ours);
        if (bSame)
        {
            if (bBad[i] == 2)
                Mgr.LogMsg("CHECK same again: "$id);
            bBad[i] = 0;
        }
        else if (bBad[i] == 0)
            bBad[i] = 1;
        else if (bBad[i] == 1)
        {
            bBad[i] = 2;
            if (Kept.ObjAt(i) != None)
                id = Kept.ObjAt(i).Class.Name$" "$id;
            Report(id, one, ours);
        }
    }
}

function bool SameValue(string a, string b)
{
    local vector va, vb;
    local int i;

    if (a == b)
        return true;
    if (a == "x" || b == "x")
        return false;
    for (i = 0; i < 3; i++)
        if (Cut(a, ",") != Cut(b, ","))
            return false;
    va.X = class'CoopManager'.static.PeerFloat(Cut(a, ","), 1000000);
    va.Y = class'CoopManager'.static.PeerFloat(Cut(a, ","), 1000000);
    va.Z = class'CoopManager'.static.PeerFloat(Cut(a, ","), 1000000);
    vb.X = class'CoopManager'.static.PeerFloat(Cut(b, ","), 1000000);
    vb.Y = class'CoopManager'.static.PeerFloat(Cut(b, ","), 1000000);
    vb.Z = class'CoopManager'.static.PeerFloat(Cut(b, ","), 1000000);
    return VSize(va - vb) < NEAR;
}

function CompareKinds(string s)
{
    local string one, c;
    local int i, k;

    while (s != "" && k < MAX_KINDS)
    {
        k++;
        one = Cut(s, ";");
        c = Cut(one, ":");
        for (i = 0; i < NumKinds; i++)
            if (Kind[i] == c)
                break;
        if (i == NumKinds)
        {
            if (NumKinds >= MAX_KINDS || c == "")
                continue;
            Kind[i] = c;
            KindNum[i] = 0;
            bKindBad[i] = 0;
            NumKinds++;
        }
        if (KindNum[i] == int(one))
        {
            if (bKindBad[i] == 2)
                Mgr.LogMsg("CHECK same again: number of "$c);
            bKindBad[i] = 0;
        }
        else if (bKindBad[i] == 0)
            bKindBad[i] = 1;
        else if (bKindBad[i] == 1)
        {
            bKindBad[i] = 2;
            Report("number of "$c, one, string(KindNum[i]));
        }
    }
}

function CompareGlobals(string s)
{
    local string ours;

    ours = Globals();
    if (s == ours)
        bGlobBad = false;
    else if (bGlobBad)
        Report("story and counters", s, ours);
    else
        bGlobBad = true;
}
