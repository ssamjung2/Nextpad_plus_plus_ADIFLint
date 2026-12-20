// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Sync's engine, the part with no platform code: when each destination is due, how fast it may be sent to, how failures
// are retried, and the Logs pipelines as Settings → Sync keeps them. Services/Sync.mm runs it.
//
// Principles (their sources in the plan): the log is the outbox, every send is safe to repeat (a QSO's identity), one clock
// per service (a token bucket each), retries back off exponentially with jitter (Building Secure and Reliable Systems,
// 2020, "Client Retry Behavior"), and a refused credential stops that service until its account is fixed.
// Settings:  syncPipelines and each pipeline's sync.<id>.… keys (declared in adif_settings.h), through load and save.
// See:       docs/SYNC_PLAN.md, sections 5 and 6.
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

// MARK: - When a destination is sent to

/// When a destination is sent to.
enum class Timing {
    AsLogged,      ///< each QSO as it comes, through the service's real-time interface, at its rate
    EndOfSession,  ///< when Sync stops, or no QSO has come for `idleMinutes`
    EveryMinutes,  ///< every `everyMinutes` (15 at least)
    Daily,         ///< once a day at `dailyAt` (HH:MM, local time)
    OnRequest,     ///< only when asked (Uploads & Confirmations, or Send Now)
};
/// The name a timing is kept under in the settings: "as-logged", "end-of-session", "every", "daily" or "on-request".
const char *timingName(Timing t);
/// The timing a kept name stands for; a name it doesn't know is AsLogged.
Timing timingFromName(std::string_view name);

/// A destination's schedule.
struct Schedule {
    Timing timing = Timing::AsLogged;  ///< when it is sent to
    int everyMinutes = 30;             ///< for EveryMinutes: the period (15 at least)
    std::string dailyAt = "23:00";     ///< for Daily: the time of day, HH:MM local time
    int idleMinutes = 20;              ///< for EndOfSession: the quiet, in minutes, that ends a session
    int holdMinutes = 0;               ///< wait this long after a QSO before sending it, so a correction lands in the log first
};

/// What a service documents about how it may be sent to (docs/SYNC_PLAN.md, section 6, with their sources).
struct Limits {
    const char *destination;    ///< the integration's id ("clublog", "qrz-logbook"...)
    double minSeconds;          ///< between two requests at least
    int perMinute;              ///< at most, 0 not stated
    int perDay;                 ///< at most, 0 not stated
    bool batches;               ///< it takes many QSOs in one request (for a backlog)
    int batchAt;                ///< a backlog this big goes as one batch rather than one at a time (0: never batched)
    Timing defaultTiming;       ///< the timing a destination of this service starts with
    const char *source;         ///< where the rule comes from
};
/// A destination's limits; one nobody documented gets one request a second, as logged.
const Limits &limitsFor(std::string_view destination);

// MARK: - How fast: a token bucket

/// A token bucket: requests at a steady rate, up to `capacity` at once. Times are seconds on the caller's clock.
class TokenBucket {
public:
    /// Full at the start: `capacity` tokens, refilled at `perSecond`.
    TokenBucket(double capacity, double perSecond) : capacity_(capacity), rate_(perSecond), tokens_(capacity) {}
    /// Takes a token, if one is there now.
    bool take(double now);
    /// The seconds until a token is there (0 when one is now).
    double waitFor(double now);
private:
    void refill(double now);
    double capacity_, rate_, tokens_, last_ = -1;
};
/// A service's bucket: one token, at the stricter of its `minSeconds` and `perMinute` (`perDay` isn't counted).
TokenBucket bucketFor(const Limits &l);

// MARK: - Failures

/// What a reply means for the QSO sent.
enum class Outcome {
    Sent,       ///< done (a duplicate the service already has counts as sent)
    Retry,      ///< try again later: a timeout, the network, 5xx, 429 (with Retry-After when given)
    Stop,       ///< the credential was refused (401, 403, the service's "bad login"): stop until its account is fixed
    Drop,       ///< this QSO can't be sent as it is (the service refused the record): mark it, go on with the others
};
/// A reply's HTTP status, in Outcome's words; `serviceSaysDuplicate` makes a refusal a success. A status it doesn't know
/// is retried.
Outcome classify(int httpStatus, bool networkFailed, bool serviceSaysDuplicate);

/// The wait in seconds before attempt `attempt` (1, 2, 3...): from 60 s doubling to an hour, of which half is fixed and half
/// is `random` (in [0, 1): "equal jitter"), so many clients don't retry together. `retryAfter`, when given, wins.
double backoffSeconds(int attempt, double random, double retryAfter = 0);

// MARK: - What is due

/// Where a destination stands, as `plan` needs it.
struct DestinationState {
    size_t waiting = 0;          ///< QSOs in the log not yet sent there
    double oldestWaiting = 0;    ///< when the oldest of them came (seconds, the same clock as now)
    double newestWaiting = 0;    ///< when the newest came
    double lastSent = 0;         ///< when it was last sent to; 0 never
    double retryAt = 0;          ///< after a failure, not before this; 0 none
    bool stopped = false;        ///< its credential was refused
    bool sessionEnded = false;   ///< Sync was stopped (End of session)
};
/// Whether a destination is due, and when.
struct Plan {
    bool due = false;       ///< send now
    double at = 0;          ///< when it will be (when not due now); 0 not scheduled
    bool batch = false;     ///< send the backlog in one request
    std::string why;        ///< "as logged", "every 30 minutes", "after a quiet 20 minutes", "waiting for the 2-minute hold"...
};
/// Whether a destination is due now, when it will be, and why, from its schedule, its service's limits and its state.
/// `now` is in seconds; `nowLocalMinutes`, the local time of day in minutes, is for Daily.
Plan plan(const Schedule &s, const Limits &l, const DestinationState &d, double now, int nowLocalMinutes);

// MARK: - The Logs pipelines, as Settings → Sync keeps them in ADIFLint.ini

/// Where a pipeline's QSOs go.
struct Destination {
    std::string kind;      ///< "log" (an ADIF file), "logbook" (a local database logbook), "account" (an online logbook)
    std::string target;    ///< the file's path, the logbook's id, or the integration's id ("clublog")
    bool on = true;        ///< sent to (off: kept, but skipped)
    Schedule schedule;     ///< when it is sent to
};
/// A pipeline: QSOs from its sources go through its steps into its destinations.
struct Pipeline {
    std::string id;                    ///< "p1"
    std::string name;                  ///< "FT8 log"
    bool on = true;                    ///< running
    /// Where its QSOs come from: application instance ids (Settings → Applications), or "file:<path>", a local log file
    /// whose QSOs added from now on it takes.
    std::vector<std::string> sources;
    std::vector<std::string> steps;    ///< in order, each as stepText writes it (a kind may come more than once)
    std::vector<Destination> destinations;  ///< in order
};
/// Whether a source is a local log file ("file:...").
bool isFileSource(std::string_view source);
/// A file source's path; "" for an application.
std::string fileOf(std::string_view source);

// MARK: - Steps

// The steps run on a QSO before it goes into the log. As kept: "station" (the station profile's fields), "country" (DXCC,
// zones, continent), "park" (the POTA or WWFF park the station is activating), "program" (SOTA, IOTA and every other
// program), "add:NAME=VALUE" (when the QSO has no NAME), "set:NAME=VALUE" (replacing one there), "remove:NAME".

/// A step, read from its kept text.
struct Step {
    std::string kind;          ///< station, country, park, program, add (add: and set:), remove; "" not a step
    std::string field, value;  ///< add and remove: the field, upper case; add: its value
    bool replace = false;      ///< add: a value already there is replaced (set:)
};
/// A step from its kept text. An add or remove whose field is still empty is a step that does nothing; text that is no
/// step has an empty kind.
Step parseStep(std::string_view text);
/// A step's kept text, as parseStep reads it.
std::string stepText(const Step &s);
/// Runs an add or remove step on a QSO; any other step, or one whose field is empty, does nothing.
void applyFieldStep(const Step &s, FieldList &qso);

/// Park or program data from the spots. The newest spot of the QSO's station (its call without /P, /M...) on its band,
/// spotted from `before` seconds before the QSO began to 10 minutes after, gives its activation's fields (SIG, SIG_INFO,
/// POTA_REF, WWFF_REF, SOTA_REF, IOTA...) where the QSO has none of them. `parks`: POTA and WWFF spots; else the other
/// programs'. Then programRefs.
void activationFromSpots(FieldList &qso, const std::vector<Spot> &spots, bool parks, long long before = 3600);
/// SIG and SIG_INFO copied into the program's own field where it is empty: POTA_REF or WWFF_REF when `parks`, else
/// SOTA_REF or IOTA.
void programRefs(FieldList &qso, bool parks);
/// A POTA park's place, where the QSO has none: GRIDSQUARE (6 characters) from where the park is, and STATE for a park in
/// one US state. The first park of POTA_REF.
void parkPlace(FieldList &qso, const PotaParks &parks);
/// A place's Maidenhead locator, 6 characters ("EN52wa"); "" for a place off the globe.
std::string gridOf(double lat, double lon);
/// Reads a setting by its key.
using Get = std::function<std::string(const std::string &key)>;
/// Writes a setting by its key.
using Set = std::function<void(const std::string &key, const std::string &value)>;
/// The pipelines, in order, read through `get`. The comma lists of sources and steps an earlier version kept still read.
std::vector<Pipeline> load(const Get &get);
/// Writes the pipelines through `set`: one key for each source and step, the earlier comma lists cleared.
void save(const std::vector<Pipeline> &pipelines, const Set &set);
/// An id no pipeline has: "p1", "p2"...
std::string newId(const std::vector<Pipeline> &pipelines);
/// One sentence on what a pipeline does: "QSOs from WSJT-X go into FT8.adi with country data; QRZ.com each as it's logged,
/// Club Log at the end of the session." `nameOf` turns a source, a step or a destination into words;
/// the sentence's own words are English, not through tr.
std::string summary(const Pipeline &p, const std::function<std::string(const std::string &kind, const std::string &id)> &nameOf);

}  // namespace adif::sync
