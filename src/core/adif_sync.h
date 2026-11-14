// Sync's engine, the part with no platform code (docs/SYNC_PLAN.md, sections 5 and 6): when each destination is due, how
// fast it may be sent to, how failures are retried, and the Logs pipelines as Settings keeps them. Sync.mm runs it.
//
// Principles (their sources in the plan): the log is the outbox, every send is safe to repeat (a QSO's identity), one clock
// per service (a token bucket each), retries back off exponentially with jitter (Building Secure and Reliable Systems,
// 2020, "Client Retry Behavior"), and a refused credential stops that service until its account is fixed.
#pragma once

#include "adif_parks.h"
#include "adif_profiles.h"
#include "adif_spots.h"

#include <cstdint>
#include <functional>
#include <string>
#include <string_view>
#include <vector>

namespace adif::sync {

// ── When a destination is sent to ──

enum class Timing {
    AsLogged,      // each QSO as it comes, through the service's real-time interface, at its rate
    EndOfSession,  // when Sync stops, or no QSO has come for `idleMinutes`
    EveryMinutes,  // every `everyMinutes` (15 at least)
    Daily,         // once a day at `dailyAt` (HH:MM, local time)
    OnRequest,     // only when asked (Uploads & Confirmations, or Send Now)
};
const char *timingName(Timing t);  // "as-logged", "end-of-session", "every", "daily", "on-request": kept in the settings
Timing timingFromName(std::string_view name);

struct Schedule {
    Timing timing = Timing::AsLogged;
    int everyMinutes = 30;
    std::string dailyAt = "23:00";
    int idleMinutes = 20;
    int holdMinutes = 0;  // wait this long after a QSO before sending it, so a correction lands in the log first
};

// What a service documents about how it may be sent to (docs/SYNC_PLAN.md, section 6, with their sources).
struct Limits {
    const char *destination;    // the integration's id ("clublog", "qrz-logbook"...)
    double minSeconds;          // between two requests at least
    int perMinute;              // at most, 0 not stated
    int perDay;                 // at most, 0 not stated
    bool batches;               // it takes many QSOs in one request (for a backlog)
    int batchAt;                // a backlog this big goes as one batch rather than one at a time (0: never batched)
    Timing defaultTiming;
    const char *source;         // where the rule comes from
};
const Limits &limitsFor(std::string_view destination);  // a destination nobody documented: one request a second, as logged

// ── How fast: a token bucket ──

class TokenBucket {
public:
    TokenBucket(double capacity, double perSecond) : capacity_(capacity), rate_(perSecond), tokens_(capacity) {}
    bool take(double now);        // a token, if one is there now
    double waitFor(double now);   // seconds until one is (0 now)
private:
    void refill(double now);
    double capacity_, rate_, tokens_, last_ = -1;
};
TokenBucket bucketFor(const Limits &l);  // from the strictest of its documented rates

// ── Failures ──

enum class Outcome {
    Sent,       // done (a duplicate the service already has counts as sent)
    Retry,      // try again later: a timeout, the network, 5xx, 429 (with Retry-After when given)
    Stop,       // the credential was refused (401, 403, the service's "bad login"): stop until its account is fixed
    Drop,       // this QSO can't be sent as it is (the service refused the record): mark it, go on with the others
};
// A reply's HTTP status, in Outcome's words; `serviceSaysDuplicate` makes a refusal a success.
Outcome classify(int httpStatus, bool networkFailed, bool serviceSaysDuplicate);

// The wait before attempt `attempt` (1, 2, 3...): from 60 s doubling to an hour, then a random part of it (`random` in
// [0, 1): "equal jitter", half fixed and half random), so many clients don't retry together. Retry-After wins when given.
double backoffSeconds(int attempt, double random, double retryAfter = 0);

// ── What is due ──

struct DestinationState {
    size_t waiting = 0;          // QSOs in the log not yet sent there
    double oldestWaiting = 0;    // when the oldest of them came (seconds, the same clock as now)
    double newestWaiting = 0;    // when the newest came
    double lastSent = 0;         // when it was last sent to; 0 never
    double retryAt = 0;          // after a failure, not before this; 0 none
    bool stopped = false;        // its credential was refused
    bool sessionEnded = false;   // Sync was stopped (End of session)
};
struct Plan {
    bool due = false;
    double at = 0;          // when it will be (when not due now); 0 not scheduled
    bool batch = false;     // send the backlog in one request
    std::string why;        // "as logged", "every 30 minutes", "after a quiet 20 minutes", "waiting for the 2-minute hold"...
};
// `nowLocalMinutes` is the local time of day in minutes, for Daily; `now` seconds.
Plan plan(const Schedule &s, const Limits &l, const DestinationState &d, double now, int nowLocalMinutes);

// ── The Logs pipelines, as Settings → Sync keeps them in ADIFLint.ini ──

struct Destination {
    std::string kind;      // "log" (an ADIF file), "logbook" (a local database logbook), "account" (an online logbook)
    std::string target;    // the file's path, the logbook's id, or the integration's id ("clublog")
    bool on = true;
    Schedule schedule;
};
struct Pipeline {
    std::string id;                    // "p1"
    std::string name;                  // "FT8 log"
    bool on = true;
    // Where its QSOs come from: application instance ids (Settings → Applications), or "file:<path>", a local log file
    // whose QSOs added from now on it takes.
    std::vector<std::string> sources;
    std::vector<std::string> steps;    // in order, each as stepText writes it (a kind may come more than once)
    std::vector<Destination> destinations;
};
bool isFileSource(std::string_view source);  // "file:..."
std::string fileOf(std::string_view source);  // its path; "" for an application

// ── Then: the steps run on a QSO before it goes into the log ──
// As kept: "station" (the station profile's fields), "country" (DXCC, zones, continent), "park" (the POTA or WWFF park
// the station is activating), "program" (SOTA, IOTA and every other program), "add:NAME=VALUE" (when the QSO has no
// NAME), "set:NAME=VALUE" (replacing one there), "remove:NAME".
struct Step {
    std::string kind;          // station, country, park, program, add, remove; "" not a step
    std::string field, value;  // add and remove: the field, upper case; add: its value
    bool replace = false;      // add: a value already there is replaced
};
Step parseStep(std::string_view text);
std::string stepText(const Step &s);
void applyFieldStep(const Step &s, FieldList &qso);  // add or remove

// Park and program data. From the spots: the newest spot of the QSO's station (its call without /P, /M...) on its band,
// spotted from `before` seconds before the QSO began to 10 minutes after, gives its activation's fields (SIG, SIG_INFO,
// POTA_REF, WWFF_REF, SOTA_REF, IOTA...) where the QSO has none of them. `parks`: POTA and WWFF spots; else the other
// programs'. Then SIG and SIG_INFO go into the program's own field (POTA_REF, WWFF_REF, SOTA_REF, IOTA) where it is empty.
void activationFromSpots(FieldList &qso, const std::vector<Spot> &spots, bool parks, long long before = 3600);
void programRefs(FieldList &qso, bool parks);
// A POTA park's place, where the QSO has none: GRIDSQUARE (6 characters) from where the park is, and STATE for a park in
// one US state. The first park of POTA_REF.
void parkPlace(FieldList &qso, const PotaParks &parks);
std::string gridOf(double lat, double lon);  // Maidenhead, 6 characters ("EN52wa")
using Get = std::function<std::string(const std::string &key)>;
using Set = std::function<void(const std::string &key, const std::string &value)>;
std::vector<Pipeline> load(const Get &get);
void save(const std::vector<Pipeline> &pipelines, const Set &set);
std::string newId(const std::vector<Pipeline> &pipelines);
// One sentence on what it does: "QSOs from WSJT-X go into FT8.adi with their country data; QRZ.com gets each as it's
// logged, Club Log at the end of the session." `nameOf` turns a source, a step or a destination into words.
std::string summary(const Pipeline &p, const std::function<std::string(const std::string &kind, const std::string &id)> &nameOf);

}  // namespace adif::sync
