//================================================================================
// CoopExtProgress - what the players have achieved: spells, cards, beans,
// ingredients, points, results, and the state of the story.
//
//  - Duels: the next student is there for both. The game counts a won duel
//    only where it was bought (CoopExtMatch.KnowDuel), so older saves differ:
//    each tells how far it is (PGD), and the other catches up.
//  - Chapter start (co-op and solo): the launcher writes what lies in levels
//    that are closed by then; it is given once, before the map loads anew.
//  - Spells: known to one, known to both (lessons).
//  - A joiner whose game was started again gets everything from the host, once
//    (PGASK; the answer is PGX, then PG). A state of the story other than
//    ours needs the map anew. Only then, and only from the host.
//    (The same when the host loads a save the guest does not have.)
//  - House points: the game rolls dice for the other houses, in each game
//    its own. The host's count (PGH), or the two would see another house win.
//    Points the guest's game gave or took go to the host (PGA), which adds
//    them unless its own game did the same (a scene both saw).
//  - One stock for both: what one spends, drinks, brews with or is robbed of
//    goes from the other's too (PGL). What only one game gave (goods from a
//    vendor, a brewed potion) shows as a difference that stays: the guest
//    tells the host (PGM), which adds it. The host's count (PGT) is right.
//    Cards only one of us got (PGC) are given to the other.
//    The guest cannot take or add more than a player could (STOCK_SPAN).
//================================================================================

class CoopExtProgress extends Object
    config(HP2Coop);

// from the launcher
var config string StartCards;   // card numbers, comma list
var config int StartBeans;
var config int StartPoints;    // for Gryffindor (lessons)
var config bool bStartBicorn;
var config bool bFetch;         // joiner, started again: the host's progress is still to come

var config int GainSpanAt, GainSum;  // host: what the guest's game changed since then

var config int StockSpanAt;     // host: since when the guest ...
var config int LostSum[8];      // ... took this from the stock
var config int MoreSum[8];      // ... and added this
var config int CardSum;         // ... and brought these cards

var CoopManager Mgr;
var int SeenStock[8];           // the stock a moment ago, -1: not known
var int Owe[8];                 // lost here, still to be told
var int More[8];                // guest: gained here since it was the host's
var int HostStock[8];           // guest: the host's, -1: not known
var float DiffAt[8];            // guest: since when nothing moved in either
var byte bMoreSaid[8];
var float StockAt, OweAt, TotalAt, CardsAt;
var string TotalSaid;
var int PeerCards[4];           // the partner's cards as last told
var float PeerCardsAt;
var float DuelsAt;
var int SaidDuels;
var string SaidQuid;
var float QuidAt;              // our duel rank as last told
var int SentSpells;             // our spell book as last told to the partner
var float SpellsSentAt;
var string SentPoints;          // host: house points as last told
var float PointsSentAt;
var int SeenPoints;             // our Gryffindor points a frame ago, -1: not known
var int OwnGain;                // host: our game's last change ...
var int OwnGainAt;
var int PeerGain, PeerGainAt;   // host: the guest's, waiting whether our game does the same
var float GainTokens, GainTokensAt;
var int AskedAt, Asks;          // joiner: wall clock of the last request, their number
var int AnsweredAt;             // host

const SPELLS_EVERY = 10.0;
const FIRST_POINTS = 8;         // Stock: Gryffindor, Hufflepuff, Ravenclaw, Slytherin
const SAME_GAIN = 20;           // seconds: both games gave the same points
const GAIN_MAX = 400;           // one gain of the guest at most ...
const GAIN_EVERY = 10.0;        // ... and one in this time, a few at once
const GAIN_BURST = 4.0;
const GAIN_SUM = 600;           // ... and together, up and down, in GAIN_SPAN seconds
const GAIN_SPAN = 600;
const ASK_AGAIN = 2;            // seconds
const ASK_TIMES = 20;
const NUM_SHARED = 8;           // Stock: up to the things for Quidditch
const NUM_SPENT = 4;            // ... of these what can be spent
const STOCK_EVERY = 0.1;
const OWE_EVERY = 0.3;
const TOTAL_EVERY = 5.0;
const DIFF_AFTER = 5.0;         // a difference that stays this long is one
const STOCK_SPAN = 600;         // seconds
const CARDS_EVERY = 8.0;
const DUELS_EVERY = 5.0;
const DUELS_MOST = 11;          // all ten won
const CARDS_MAX = 12;           // cards the guest may bring in STOCK_SPAN
const NUM_CARDS = 101;
const CARD_BITS = 26;           // cards in one number of a message
const HEALTH_PER_SET = 100;     // ten bronze cards: one more unit of health
const HEALTH_MAX = 600;

function Init(CoopManager m)
{
    Mgr = m;
    GainTokens = GAIN_BURST;
    LinkReset();
}

function Keep()
{
    local int i;

    default.StartCards = StartCards;
    default.StartBeans = StartBeans;
    default.StartPoints = StartPoints;
    default.bStartBicorn = bStartBicorn;
    default.bFetch = bFetch;
    default.GainSpanAt = GainSpanAt;
    default.GainSum = GainSum;
    default.StockSpanAt = StockSpanAt;
    default.CardSum = CardSum;
    for (i = 0; i < NUM_SHARED; i++)
    {
        default.LostSum[i] = LostSum[i];
        default.MoreSum[i] = MoreSum[i];
    }
    SaveConfig();
}

// The connection (or a level) starts: say our spells at once.
function LinkReset()
{
    SpellsSentAt = -100;
    PointsSentAt = -100;
    AnsweredAt = 0;
    SeenPoints = -1;
    TotalSaid = "";
    PeerCardsAt = 0;
    DuelsAt = -100;
    ForgetStock();
}

function Tick(float dt)
{
    SpellsTick();
    PointsTick();
    StockTick();
    CardsTick();
    DuelsTick();
    QuidTick();
    AskTick();
}

// ---------------------------------------------------------------------------
// Chapter start
// ---------------------------------------------------------------------------

function ChapterStart()
{
    local string rest;
    local int i, n, given;

    if (Mgr.Player == None || Mgr.Player.managerStatus == None)
        return;
    rest = StartCards;
    while (rest != "")
    {
        i = InStr(rest, ",");
        if (i < 0)
            i = Len(rest);
        n = int(Left(rest, i));
        rest = Mid(rest, i + 1);
        if (GiveCard(n))
            given++;
    }
    if (StartBeans > 0)
        Mgr.Player.managerStatus.AddBeans(Min(StartBeans, 999));
    if (StartPoints > 0)
        Stock(FIRST_POINTS).SetCount(Clamp(StartPoints, 0, 999));
    if (bStartBicorn)
        Mgr.Player.managerStatus.AddBicorn(1);
    if (given > 0 || StartBeans > 0)
        Mgr.LogMsg("chapter start: "$given$" cards, "$StartBeans$" beans, "$StartPoints$" points, bicorn "$bStartBicorn);
    ForgetStock();
    StartCards = "";
    StartBeans = 0;
    StartPoints = 0;
    bStartBicorn = false;
    Keep();
}

// ---------------------------------------------------------------------------
// Cards
// ---------------------------------------------------------------------------

function StatusItem Item(class<StatusGroup> g, class<StatusItem> i)
{
    return Mgr.Player.managerStatus.GetStatusItem(g, i);
}

function StatusItemWizardCards Bronze()
{
    return StatusItemWizardCards(Item(class'StatusGroupWizardCards', class'StatusItemBronzeCards'));
}

// The list card number n belongs to; none: no such card.
function StatusItemWizardCards ListOf(int n)
{
    local class<Actor> c;

    if (n < 1 || n > NUM_CARDS)
        return None;
    c = Bronze().GetCardClassFromId(n);
    if (c == None)
        return None;
    if (ClassIsChildOf(c, class'BronzeCards'))
        return Bronze();
    if (ClassIsChildOf(c, class'SilverCards'))
        return StatusItemWizardCards(Item(class'StatusGroupWizardCards', class'StatusItemSilverCards'));
    if (ClassIsChildOf(c, class'Goldcards'))
        return StatusItemWizardCards(Item(class'StatusGroupWizardCards', class'StatusItemGoldCards'));
    return None;
}

// As if collected, without the celebration.
function bool GiveCard(int n)
{
    local StatusItemWizardCards l;
    local int before;

    l = ListOf(n);
    if (l == None || l.IsOwnedByHarry(n))
        return false;
    before = l.nCount;
    l.SetCardOwner(n, l.ECardOwner.CardOwner_Harry);
    if (l == Bronze() && l.nCount / 10 > before / 10)
        Item(class'StatusGroupHealth', class'StatusItemHealth').IncrementCountPotential(HEALTH_PER_SET);
    return true;
}

// The host does not have it (we got it after the save the host is at).
function DropCard(int n)
{
    local StatusItemWizardCards l;
    local StatusItem h;
    local int before;

    l = ListOf(n);
    if (l == None || !l.IsOwnedByHarry(n))
        return;
    before = l.nCount;
    l.SetCardOwner(n, l.ECardOwner.CardOwner_None);
    if (l == Bronze() && l.nCount / 10 < before / 10)
    {
        h = Item(class'StatusGroupHealth', class'StatusItemHealth');
        h.IncrementCountPotential(-HEALTH_PER_SET);
        h.SetCount(h.nCount);
    }
}

// Four numbers with a bit for each card of ours, or of the vendors.
function string CardBits(bool bVendor)
{
    local string s;
    local int n, m;
    local StatusItemWizardCards l;

    for (n = 1; n <= 4 * CARD_BITS; n++)
    {
        l = ListOf(n);
        if (l != None && ((bVendor && l.IsOwnedByVendor(n)) || (!bVendor && l.IsOwnedByHarry(n))))
            m = m | (1 << ((n - 1) % CARD_BITS));
        if (n % CARD_BITS == 0)
        {
            s = s$"|"$m;
            m = 0;
        }
    }
    return s;
}

// ---------------------------------------------------------------------------
// Spells (lessons). Both play the same story, so a spell one of us has
// learned is learned by both: a lesson the partner's cutscene cut short, or
// one finished while the other was away.
// ---------------------------------------------------------------------------

function class<baseSpell> BookSpell(int i)
{
    switch (i)
    {
        case 0: return class'spellFlipendo';
        case 1: return class'spellLumos';
        case 2: return class'spellAlohomora';
        case 3: return class'spellSkurge';
        case 4: return class'spellRictusempra';
        case 5: return class'spellDiffindo';
        case 6: return class'spellSpongify';
    }
    return None;
}

function int OwnSpells()
{
    local int i, m;

    for (i = 0; i < 7; i++)
        if (Mgr.Player.SpellBook[BookSpell(i).default.SpellType] != None)
            m = m | (1 << i);
    return m;
}

// Only the seven spells above, by number: nothing else can be added.
// bExact: and those of them the host does not have go.
function TakeSpells(int m, optional bool bExact)
{
    local int i;
    local class<baseSpell> s;

    for (i = 0; i < 7; i++)
    {
        s = BookSpell(i);
        if ((m & (1 << i)) != 0 && Mgr.Player.SpellBook[s.default.SpellType] == None)
        {
            Mgr.Player.AddToSpellBook(s);
            Mgr.LogMsg("spell "$string(s.Name)$" learned (the partner has it)");
        }
        else if (bExact && (m & (1 << i)) == 0)
            Mgr.Player.SpellBook[s.default.SpellType] = None;
    }
}

// Host: a guest brings only spells the story has reached, or it would put
// all of them into our saves. (The story moves on a moment after a lesson.)
function int MayKnow()
{
    local int m, s;

    if (!Mgr.bIsHost)
        return 127;
    m = 7;   // Flipendo, Lumos, Alohomora
    s = StateNumber();
    if (s >= 30)
        m = m | 16;   // Rictusempra
    if (s >= 60)
        m = m | 8;    // Skurge
    if (s >= 80)
        m = m | 32;   // Diffindo
    if (s >= 130)
        m = m | 64;   // Spongify
    return m;
}

function SpellsTick()
{
    local int m;

    // (not before the host's are here: ours may be of another save)
    if (!Mgr.bConnected || Mgr.Player == None || Pending() || CoopExtMain(Mgr.Ext).Session.OldWorld())
        return;
    m = OwnSpells();
    if (m != SentSpells || Mgr.Level.TimeSeconds - SpellsSentAt > SPELLS_EVERY)
    {
        SentSpells = m;
        SpellsSentAt = Mgr.Level.TimeSeconds;
        Mgr.SendPeer("SPELLS|"$m);
    }
}

// ---------------------------------------------------------------------------
// Everything, for a joiner who came back
// ---------------------------------------------------------------------------

// The joiner is not placed beside the host before it is here.
function bool Pending()
{
    return bFetch && !Mgr.bIsHost;
}

// Our game holds the shared save the host loads too: ask after that load.
function AskTick()
{
    if (!Pending() || !Mgr.bConnected || Mgr.Player == None || Mgr.bChapterReload || Mgr.bRejoinLoad
        || CoopExtMain(Mgr.Ext).Rejoin.WaitsForHostLoad())
        return;
    if (AskedAt != 0 && !Mgr.WallPassed(AskedAt, ASK_AGAIN))
        return;
    if (Asks >= ASK_TIMES)
    {
        Mgr.LogMsg("progress: no answer from the host, going on");
        bFetch = false;
        Keep();
        return;
    }
    Asks++;
    AskedAt = Max(1, Mgr.WallSeconds());
    Mgr.SendPeer("PGASK");
}

// The counted stock, by number (both directions of the message).
function StatusItem Stock(int i)
{
    switch (i)
    {
        case 0: return Item(class'StatusGroupJellybeans', class'StatusItemJellybeans');
        case 1: return Item(class'StatusGroupPotionIngr', class'StatusItemFlobberMucus');
        case 2: return Item(class'StatusGroupPotionIngr', class'StatusItemWiggenBark');
        case 3: return Item(class'StatusGroupPotions', class'StatusItemWiggenwell');
        case 4: return Item(class'StatusGroupPolyIngr', class'StatusItemBicorn');
        case 5: return Item(class'StatusGroupPolyIngr', class'StatusItemBoomslang');
        case 6: return Item(class'StatusGroupQGear', class'StatusItemNimbus');
        case 7: return Item(class'StatusGroupQGear', class'StatusItemQArmor');
        case 8: return Item(class'StatusGroupHousePoints', class'StatusItemGryffindorPts');
        case 9: return Item(class'StatusGroupHousePoints', class'StatusItemHufflePuffPts');
        case 10: return Item(class'StatusGroupHousePoints', class'StatusItemRavenclawPts');
        case 11: return Item(class'StatusGroupHousePoints', class'StatusItemSlytherinPts');
    }
    return None;
}

// ---------------------------------------------------------------------------
// One stock for both
// ---------------------------------------------------------------------------

// It was set, not gained or spent.
function ForgetStock()
{
    local int i;

    for (i = 0; i < NUM_SHARED; i++)
    {
        SeenStock[i] = -1;
        HostStock[i] = -1;
        Owe[i] = 0;
        More[i] = 0;
        bMoreSaid[i] = 0;
    }
}

function SetStock(int i, int n)
{
    Stock(i).SetCount(n);
    SeenStock[i] = Stock(i).nCount;
    DiffAt[i] = Mgr.Level.TimeSeconds;
}

function StockTick()
{
    local int i, now;
    local string s;

    if (Mgr.Level.TimeSeconds < StockAt || Mgr.Player == None || Mgr.Player.managerStatus == None)
        return;
    StockAt = Mgr.Level.TimeSeconds + STOCK_EVERY;
    // (what is gained or spent in a world we are about to leave does not count)
    if (!Mgr.bConnected || Pending() || Mgr.bChapterReload || Mgr.bRejoinLoad || CoopExtMain(Mgr.Ext).Session.OldWorld())
    {
        ForgetStock();
        return;
    }
    for (i = 0; i < NUM_SHARED; i++)
    {
        now = Stock(i).nCount;
        if (SeenStock[i] >= 0 && now != SeenStock[i])
        {
            DiffAt[i] = Mgr.Level.TimeSeconds;
            if (now > SeenStock[i])
                More[i] += now - SeenStock[i];
            else if (i < NUM_SPENT)
                Owe[i] += SeenStock[i] - now;
        }
        SeenStock[i] = now;
        s = s$now$",";
    }
    // (the shop looks at these)
    if (SeenStock[6] > 0)
        Mgr.Player.bHaveNimbus2001 = true;
    if (SeenStock[7] > 0)
        Mgr.Player.bHaveQArmor = true;
    if (Mgr.Level.TimeSeconds - OweAt > OWE_EVERY)
        for (i = 0; i < NUM_SPENT; i++)
            if (Owe[i] > 0)
            {
                OweAt = Mgr.Level.TimeSeconds;
                Mgr.SendPeer("PGL|"$i$"|"$Owe[i]);
                Owe[i] = 0;
            }
    if (Mgr.bIsHost)
    {
        if ((s != TotalSaid && Mgr.Level.TimeSeconds - TotalAt > 1) || Mgr.Level.TimeSeconds - TotalAt > TOTAL_EVERY)
        {
            TotalSaid = s;
            TotalAt = Mgr.Level.TimeSeconds;
            Mgr.SendPeer("PGT|"$s);
        }
    }
    else if (!Mgr.InCutscene() && !Mgr.CutsceneHeld())
        for (i = 0; i < NUM_SHARED; i++)
            Settle(i);
}

// Guest: a difference to the host's count that stays.
function Settle(int i)
{
    local int d;

    if (HostStock[i] < 0)
        return;
    d = SeenStock[i] - HostStock[i];
    if (d == 0)
    {
        More[i] = 0;
        bMoreSaid[i] = 0;
        return;
    }
    if (Mgr.Level.TimeSeconds - DiffAt[i] < DIFF_AFTER)
        return;
    if (d > 0 && More[i] > 0 && bMoreSaid[i] == 0)
    {
        bMoreSaid[i] = 1;
        DiffAt[i] = Mgr.Level.TimeSeconds;
        Mgr.SendPeer("PGM|"$i$"|"$Min(d, More[i]));
        return;
    }
    Mgr.LogMsg("stock "$i$": "$SeenStock[i]$" to the host's "$HostStock[i]);
    SetStock(i, HostStock[i]);
    More[i] = 0;
    bMoreSaid[i] = 0;
}

function int LostMax(int i)
{
    if (i == 0)
        return 1500;
    if (i == 3)
        return 25;
    return 60;
}

function int MoreMax(int i)
{
    if (i == 0)
        return 600;
    if (i == 3)
        return 10;
    if (i < 3)
        return 30;
    return 1;
}

function SpanTick()
{
    local int i;

    if (!Mgr.WallPassed(StockSpanAt, STOCK_SPAN))
        return;
    StockSpanAt = Mgr.WallSeconds();
    CardSum = 0;
    for (i = 0; i < NUM_SHARED; i++)
    {
        LostSum[i] = 0;
        MoreSum[i] = 0;
    }
}

// PGL (lost there) and PGM (gained only there).
function TakeStock(bool bMore, int i, int d)
{
    if (i < 0 || i >= NUM_SHARED || d <= 0 || (!bMore && i >= NUM_SPENT) || (bMore && !Mgr.bIsHost))
        return;
    if (Mgr.bIsHost)
    {
        SpanTick();
        if (bMore)
        {
            d = Min(d, MoreMax(i) - MoreSum[i]);
            MoreSum[i] += Max(0, d);
        }
        else
        {
            d = Min(d, LostMax(i) - LostSum[i]);
            LostSum[i] += Max(0, d);
        }
        if (d <= 0)
            return;
        Keep();
    }
    // (what we lost or gained this very moment still counts)
    if (SeenStock[i] >= 0)
    {
        StockAt = 0;
        StockTick();
    }
    if (bMore)
        SetStock(i, Min(9999, Stock(i).nCount + d));
    else
        SetStock(i, Stock(i).nCount - d);
}

function TakeTotal(string s)
{
    local string f[24];
    local int i, n;

    if (Mgr.bIsHost || class'CoopManager'.static.StrSplit(s, ",", f) < NUM_SHARED)
        return;
    for (i = 0; i < NUM_SHARED; i++)
    {
        n = Num(f[i], 0, 9999);
        if (n != HostStock[i])
            DiffAt[i] = Mgr.Level.TimeSeconds;
        HostStock[i] = n;
    }
}

// Cards only one of us got (bought, or won while the other was away).
function CardsTick()
{
    local string s;

    if (!Mgr.bConnected || Mgr.Player == None || Mgr.Player.managerStatus == None || Pending()
        || Mgr.bChapterReload || Mgr.bRejoinLoad || CoopExtMain(Mgr.Ext).Session.OldWorld() || Mgr.Level.TimeSeconds - CardsAt < CARDS_EVERY)
        return;
    CardsAt = Mgr.Level.TimeSeconds;
    Mgr.SendPeer("PGC"$CardBits(false));
}

// Quidditch: the matches we have won, so the board is the same in both games.
function QuidTick()
{
    local string s;
    local harry p;
    local int i;

    p = Mgr.Player;
    if (!Mgr.bConnected || p == None || Mgr.Level.TimeSeconds - QuidAt < 1 || Pending() || Mgr.bChapterReload || Mgr.bRejoinLoad
        || Mgr.RemoteMap != Mgr.MapName() || Mgr.MapName() == "QUIDDITCH" || !CoopExtMain(Mgr.Ext).Session.SameWorld())
        return;
    s = "PGQ";
    for (i = 0; i < 6; i++)
        s = s$"|"$p.quidGameResults[i].myScore$","$p.quidGameResults[i].OpponentScore$","$int(p.quidGameResults[i].bWon);
    if (s == SaidQuid && Mgr.Level.TimeSeconds - QuidAt < DUELS_EVERY)
        return;
    QuidAt = Mgr.Level.TimeSeconds;
    SaidQuid = s;
    Mgr.SendPeer(s);
}

function TakeQuid(out string parts[24])
{
    local harry p;
    local string f[24];
    local int i;

    p = Mgr.Player;
    if (Pending() || p == None || Mgr.RemoteMap != Mgr.MapName() || Mgr.MapName() == "QUIDDITCH" || CoopExtMain(Mgr.Ext).Session.OldWorld())
        return;
    for (i = 0; i < 6; i++)
    {
        if (p.quidGameResults[i].bWon || class'CoopManager'.static.StrSplit(parts[3 + i], ",", f) < 3 || f[2] != "1")
            continue;
        p.quidGameResults[i].myScore = Num(f[0], 0, 9999);
        p.quidGameResults[i].OpponentScore = Num(f[1], 0, 9999);
        p.quidGameResults[i].HousePoints = Max(p.quidGameResults[i].myScore - p.quidGameResults[i].OpponentScore, 0);
        p.quidGameResults[i].bWon = true;
        p.quidGameResults[i].bLocked = false;
        Mgr.LogMsg("quidditch: "$Mgr.RemoteName$" has won match "$i);
    }
}

// Who starts a match says which: the game chooses the opponent by it.
function TellMatch()
{
    if (Mgr.bConnected && Mgr.Player != None)
        Mgr.SendPeer("PGN|"$Mgr.Player.curQuidMatchNum);
}

function TakeMatch(int i)
{
    if (Pending() || Mgr.Player == None || Mgr.MapName() == "QUIDDITCH")
        return;
    if (Mgr.Player.curQuidMatchNum != i)
        Mgr.LogMsg("quidditch: match "$i$" as "$Mgr.RemoteName$", ours was "$Mgr.Player.curQuidMatchNum);
    Mgr.Player.curQuidMatchNum = i;
}

function DuelsTick()
{
    if (!Mgr.bConnected || Mgr.Player == None || Pending() || Mgr.bChapterReload || Mgr.bRejoinLoad || Mgr.RemoteMap != Mgr.MapName()
        || !CoopExtMain(Mgr.Ext).Session.SameWorld()
        || (Mgr.Player.DuelRankHarry == SaidDuels && Mgr.Level.TimeSeconds - DuelsAt < DUELS_EVERY))
        return;
    DuelsAt = Mgr.Level.TimeSeconds;
    SaidDuels = Mgr.Player.DuelRankHarry;
    Mgr.SendPeer("PGD|"$SaidDuels);
}

// The partner has won more duels: their next student waits for us, too.
function TakeDuels(int rank)
{
    local Characters c;
    local harry p;

    p = Mgr.Player;
    if (Pending() || Mgr.RemoteMap != Mgr.MapName() || CoopExtMain(Mgr.Ext).Session.OldWorld() || rank <= p.DuelRankHarry)
        return;
    Mgr.LogMsg("duels: "$Mgr.RemoteName$" is at "$rank$", we were at "$p.DuelRankHarry);
    p.curWizardDuelRank = Max(0, p.curWizardDuelRank - (rank - p.DuelRankHarry));
    p.DuelRankHarry = rank;
    foreach Mgr.AllActors(class'Characters', c)
        if (c.DuelRank > 0 && c.DuelLevelTrigger == None)
            c.SetEverythingForTheDuel();
}

// A card the partner picked up is ours at the same moment. (It lay in our own
// world: no limit as for those they only name, or it would be lost.)
function PeerTook(HProp p)
{
    local WizardCardIcon w;

    w = WizardCardIcon(p);
    if (w == None || Pending() || Mgr.Player == None || Mgr.Player.managerStatus == None)
        return;
    if (GiveCard(w.Id))
        Mgr.LogMsg("card "$w.Id$" picked up by "$Mgr.RemoteName);
}

function PeerCard(int n)
{
    if ((Mgr.bIsHost && CardSum >= CARDS_MAX) || !GiveCard(n))
        return;
    CardSum++;
    Mgr.LogMsg("card "$n$" from "$Mgr.RemoteName);
    if (Mgr.bIsHost)
        Keep();
}

// Given when the partner had it in the message before as well: one picked up
// in both games is still flying to the corner of the screen in ours.
function TakeCards(out string parts[24], int n)
{
    local int i, k, m, both;
    local bool bLong;

    if (n < 7 || Pending() || Mgr.InCutscene())
        return;
    if (PeerCardsAt > 0 && Mgr.Level.TimeSeconds - PeerCardsAt < CARDS_EVERY / 2)
        return;
    bLong = PeerCardsAt > 0;
    PeerCardsAt = Mgr.Level.TimeSeconds;
    SpanTick();
    for (k = 0; k < 4; k++)
    {
        m = int(parts[3 + k]);
        both = 0;
        if (bLong)
            both = m & PeerCards[k];
        PeerCards[k] = m;
        for (i = 0; both != 0 && i < CARD_BITS; i++)
        {
            if ((both & (1 << i)) != 0)
                PeerCard(k * CARD_BITS + i + 1);
        }
    }
}

function PointsTick()
{
    local string s;
    local int i;

    if (!Mgr.bConnected || Mgr.Player == None || Mgr.Player.managerStatus == None)
        return;
    GainTick();
    if (!Mgr.bIsHost)
        return;
    for (i = 0; i < 4; i++)
        s = s$"|"$Stock(FIRST_POINTS + i).nCount;
    if (s != SentPoints || Mgr.Level.TimeSeconds - PointsSentAt > SPELLS_EVERY)
    {
        SentPoints = s;
        PointsSentAt = Mgr.Level.TimeSeconds;
        Mgr.SendPeer("PGH"$s);
    }
}

// Gryffindor's points changed in our own game.
function GainTick()
{
    local int now, d;

    if (CoopExtMain(Mgr.Ext).Session.OldWorld())
    {
        SeenPoints = -1;
        return;
    }
    now = Stock(FIRST_POINTS).nCount;
    if (SeenPoints >= 0)
        d = now - SeenPoints;
    // (the guest: only from the host's first count on)
    if (SeenPoints >= 0 || Mgr.bIsHost)
        SeenPoints = now;
    if (d != 0 && !Mgr.bIsHost)
        Mgr.SendPeer("PGA|"$d);
    if (!Mgr.bIsHost)
        return;
    if (d != 0)
    {
        if (PeerGain != 0 && (d > 0) == (PeerGain > 0))
            PeerGain = 0;
        else
        {
            OwnGain = d;
            OwnGainAt = Mgr.WallSeconds();
        }
    }
    if (Mgr.WallPassed(PeerGainAt, SAME_GAIN))
        BookGain();
}

// Host: the guest's points that waited count now.
function BookGain()
{
    if (PeerGain == 0 || Mgr.Player == None || Mgr.Player.managerStatus == None)
        return;
    SeenPoints = Clamp(Stock(FIRST_POINTS).nCount + PeerGain, 0, 9999);
    Stock(FIRST_POINTS).SetCount(SeenPoints);
    Mgr.LogMsg("points: "$PeerGain$" from "$Mgr.RemoteName);
    PeerGain = 0;
}

// Host: the guest's game gave points.
function TakeGain(int d)
{
    GainTokens = FMin(GAIN_BURST, GainTokens + (Mgr.Level.TimeSeconds - GainTokensAt) / GAIN_EVERY);
    GainTokensAt = Mgr.Level.TimeSeconds;
    if (d == 0 || GainTokens < 1)
        return;
    GainTokens -= 1;
    if (OwnGain != 0 && (d > 0) == (OwnGain > 0) && !Mgr.WallPassed(OwnGainAt, SAME_GAIN))
    {
        OwnGain = 0;
        return;
    }
    d = Clamp(d, -GAIN_MAX, GAIN_MAX);
    if (Mgr.WallPassed(GainSpanAt, GAIN_SPAN))
    {
        GainSpanAt = Mgr.WallSeconds();
        GainSum = 0;
    }
    if (GainSum + Abs(d) > GAIN_SUM)
        return;
    GainSum += Abs(d);
    Keep();
    PeerGain = Clamp(PeerGain + d, -GAIN_MAX, GAIN_MAX);
    PeerGainAt = Mgr.WallSeconds();
}

function TakePoints(out string parts[24], int n)
{
    local int i;

    if (n < 7 || Mgr.bIsHost)
        return;
    GainTick();
    for (i = 0; i < 4; i++)
        Stock(FIRST_POINTS + i).SetCount(Num(parts[3 + i], 0, 9999));
    SeenPoints = Stock(FIRST_POINTS).nCount;
}

// (without one the game says "None")
function bool HasState()
{
    return Left(Caps(Mgr.Player.CurrentGameState), 6) == "GSTATE";
}

function int StateNumber()
{
    if (!HasState())
        return 0;
    return int(Mid(Mgr.Player.CurrentGameState, 6));
}

// ... for the partner. A game started on a map of its own may have no state at
// all: state 0 would switch things off there that we see (scenes of a level).
function string StorySaid()
{
    if (!HasState())
        return "";
    return string(StateNumber());
}

function Answer()
{
    local harry p;
    local string s;
    local int i;

    if (AnsweredAt != 0 && !Mgr.WallPassed(AnsweredAt, ASK_AGAIN))
        return;
    AnsweredAt = Max(1, Mgr.WallSeconds());
    p = Mgr.Player;
    s = "PGX|"$p.curWizardDuel$","$p.curWizardDuelRank$","$p.lastUnlockedDuelist$","$p.DuelRankHarry$","$p.DuelRankOppon
        $","$p.DuelRankBeans$","$p.curQuidMatchNum;
    for (i = 0; i < 6; i++)
        s = s$"|"$p.quidGameResults[i].myScore$","$p.quidGameResults[i].OpponentScore$","$p.quidGameResults[i].HousePoints
            $","$int(p.quidGameResults[i].bLocked)$","$int(p.quidGameResults[i].bWon);
    for (i = 0; i < 4; i++)
        s = s$"|"$p.ChallengeScores[i].nHighScore$","$p.ChallengeScores[i].nMaxScore;
    Mgr.SendPeer(s);
    s = "";
    for (i = 0; Stock(i) != None; i++)
        s = s$Stock(i).nCount$",";
    Mgr.SendPeer("PG|"$StorySaid()$CardBits(false)$CardBits(true)$"|"$s$"|"$OwnSpells());
    Mgr.LogMsg("progress: sent to "$Mgr.RemoteName);
}

static function int Num(string s, int lo, int hi)
{
    return Clamp(int(s), lo, hi);
}

function TakeResults(out string parts[24], int n)
{
    local harry p;
    local string f[24];
    local int i;

    if (n < 14)
        return;
    p = Mgr.Player;
    if (class'CoopManager'.static.StrSplit(parts[3], ",", f) >= 7)
    {
        p.curWizardDuel = Num(f[0], 0, 9);
        p.curWizardDuelRank = Num(f[1], 0, 10);
        p.lastUnlockedDuelist = Num(f[2], 0, 9);
        p.DuelRankHarry = Num(f[3], 0, DUELS_MOST);
        p.DuelRankOppon = Num(f[4], 0, 10);
        p.DuelRankBeans = Num(f[5], 0, 999);
        p.curQuidMatchNum = Num(f[6], 0, 5);
    }
    for (i = 0; i < 6; i++)
        if (class'CoopManager'.static.StrSplit(parts[4 + i], ",", f) >= 5)
        {
            p.quidGameResults[i].myScore = Num(f[0], 0, 9999);
            p.quidGameResults[i].OpponentScore = Num(f[1], 0, 9999);
            p.quidGameResults[i].HousePoints = Num(f[2], -9999, 9999);
            p.quidGameResults[i].bLocked = f[3] == "1";
            p.quidGameResults[i].bWon = f[4] == "1";
        }
    for (i = 0; i < 4; i++)
        if (class'CoopManager'.static.StrSplit(parts[10 + i], ",", f) >= 2)
        {
            p.ChallengeScores[i].nHighScore = Num(f[0], 0, 9999);
            p.ChallengeScores[i].nMaxScore = Num(f[1], 0, 9999);
        }
}

function TakeAll(out string parts[24], int n)
{
    local string f[24], gs;
    local int i, k, story, cards;
    local StatusItemWizardCards l;

    if (n < 14)
        return;
    bFetch = false;
    for (i = 1; i <= NUM_CARDS; i++)
    {
        k = (i - 1) / CARD_BITS;
        if ((int(parts[4 + k]) & (1 << ((i - 1) % CARD_BITS))) != 0)
        {
            if (GiveCard(i))
                cards++;
        }
        else
            DropCard(i);
        if ((int(parts[4 + k]) & (1 << ((i - 1) % CARD_BITS))) == 0 && (int(parts[8 + k]) & (1 << ((i - 1) % CARD_BITS))) != 0)
        {
            l = ListOf(i);
            if (l != None && l.IsOwnedByNone(i))
                l.SetCardOwner(i, l.ECardOwner.CardOwner_Vendor);
        }
    }
    k = class'CoopManager'.static.StrSplit(parts[12], ",", f);
    for (i = 0; i < k && Stock(i) != None; i++)
        Stock(i).SetCount(Num(f[i], 0, 9999));
    SeenPoints = Stock(FIRST_POINTS).nCount;
    ForgetStock();
    // (the shop looks at these)
    Mgr.Player.bHaveNimbus2001 = Stock(6).nCount > 0;
    Mgr.Player.bHaveQArmor = Stock(7).nCount > 0;
    TakeSpells(int(parts[13]) & 127, true);
    Keep();
    story = Num(parts[3], 0, 180);
    Mgr.LogMsg("progress: from "$Mgr.RemoteName$", "$cards$" cards more, "$Stock(0).nCount$" beans, state "$story$" (ours "$StateNumber()$")");
    if (parts[3] == "" && !HasState())
        return;
    // (a new game has no state until the end of Privet Drive, we started without one)
    if (story == StateNumber() && (story != 0 || Mgr.Player.CurrentGameState ~= "GSTATE000" || Mgr.MapName() == "PRIVETDR"))
        return;
    // the story is elsewhere: this map as it is then
    gs = "GState"$Right("00"$story, 3);
    if (Mgr.Player.SetGameState(gs))
    {
        Mgr.bChapterReload = true;
        Mgr.ChapterReloadAt = Mgr.Level.TimeSeconds;
    }
}

function bool PeerMessage(out string parts[24], int n)
{
    if (parts[2] == "SPELLS")
    {
        if (n >= 4 && Mgr.Player != None)
            TakeSpells(int(parts[3]) & MayKnow());
        return true;
    }
    if (Left(parts[2], 2) != "PG")
        return false;
    if (Mgr.Player == None || Mgr.Player.managerStatus == None)
        return true;
    if (parts[2] == "PGASK")
    {
        if (Mgr.bIsHost)
        {
            Answer();
            CoopExtMain(Mgr.Ext).Rejoin.PlacePartner();
        }
    }
    else if (parts[2] == "PGA")
    {
        if (Mgr.bIsHost && n >= 4)
            TakeGain(int(parts[3]));
    }
    else if (parts[2] == "PGH")
        TakePoints(parts, n);
    else if (parts[2] == "PGL" || parts[2] == "PGM")
    {
        if (n >= 5 && !Pending() && parts[3] == string(int(parts[3])))
            TakeStock(parts[2] == "PGM", int(parts[3]), Num(parts[4], 0, 999));
    }
    else if (parts[2] == "PGT")
    {
        if (n >= 4 && !Pending())
            TakeTotal(parts[3]);
    }
    else if (parts[2] == "PGD")
    {
        if (n >= 4)
            TakeDuels(Num(parts[3], 0, DUELS_MOST));
    }
    else if (parts[2] == "PGQ")
    {
        if (n >= 9)
            TakeQuid(parts);
    }
    else if (parts[2] == "PGN")
    {
        if (n >= 4)
            TakeMatch(Num(parts[3], 0, 5));
    }
    else if (parts[2] == "PGC")
        TakeCards(parts, n);
    else if (Pending() && AskedAt != 0)
    {
        if (parts[2] == "PGX")
            TakeResults(parts, n);
        else if (parts[2] == "PG")
            TakeAll(parts, n);
    }
    return true;
}
