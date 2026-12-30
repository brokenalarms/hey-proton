# ALERTS
# Stay in inbox, although may expire.
# Don't resurface anything else to inbox besides alerts past migration date
#
# Rules:
# - ANY match in here MUST call 'stop'.
# - Matches in here with received date beyond migration date MUST be sent to inbox.

# Newsletters are handled by the feed filter; skip all alert rules.
if header :list "from" ":addrbook:personal?label=Newsletters" {
  return;
}

# ALERTS - Potentially serious security alerts
# Surface regardless of age, to make sure to delete if no longer relevant.

if allof(
  not header :comparator "i;unicode-casemap" :matches "subject" [
    "*benefits*",
    "*deposit*", # No "security deposit"
    "*offer*" # no "declined offer"
  ],
  header :comparator "i;unicode-casemap" :matches "subject" [
    "*breach*",
    "*card*not*",
    "*declin*",
    "*identity*",
    "*fraud*",
    "*large purchase*",
    "*security*"
  ]
) {
  fileinto "alerts";
  fileinto "security";
  if string :comparator "i;ascii-numeric" :value "ge" "${received_julian_day}" "${migration_julian_day}" {
    fileinto "inbox";
  }
  stop;
}

# ALERTS - failed email deliveries

if allof(
  header :comparator "i;unicode-casemap" :matches [
    "from",
    "X-Simplelogin-Original-From"
  ] [
    "*mail delivery subsystem*"
  ],

  header :comparator "i;unicode-casemap" :matches "subject" [
    "*delivery status*"
  ]
) {
  expire "day" "${non_critical_alerts_expiry_days}";
  fileinto "expiring";
  fileinto "alerts";
  if string :comparator "i;ascii-numeric" :value "ge" "${received_julian_day}" "${migration_julian_day}" {
    fileinto "inbox";
  }
  stop;
}

# ALERTS - discount codes (long expiration)

if allof(
  header :comparator "i;unicode-casemap" :regex "subject" [
    ".*(^|[^a-zA-Z0-9])[0-9]{1,3}% ?off([^a-zA-Z0-9]|$).*",
    ".*(^|[^a-zA-Z0-9])coupon([^a-zA-Z0-9]|$).*",
    ".*(^|[^a-zA-Z0-9])discount([^a-zA-Z0-9]|$).*",
    ".*(^|[^a-zA-Z0-9])sale([^a-zA-Z0-9]|$).*",
    ".*(^|[^a-zA-Z0-9])voucher([^a-zA-Z0-9]|$).*",
    # Capital One Shopping - "Activate Rewards on items like...", "Spend $75, get $25 in Rewards"
    ".*(^|[^a-zA-Z0-9])(activate|earn|get).*rewards([^a-zA-Z0-9]|$).*",
    ".*(^|[^a-zA-Z0-9])spend \\$?[0-9]+([^a-zA-Z0-9]|$).*"
  ],
  not header :comparator "i;unicode-casemap" :regex "subject" [
    ".*(^|[^a-zA-Z0-9])download([^a-zA-Z0-9]|$).*"
]) {
  fileinto "shopping";
  fileinto "alerts";
  expire "day" "${paper_trail_expiry_relative_days}";
  fileinto "expiring";
  if string :comparator "i;ascii-numeric" :value "ge" "${received_julian_day}" "${migration_julian_day}" {
    fileinto "inbox";
  }
  stop;
}

# ALERTS - exclusions
# All subject to date check to avoid dredging up old irrelevant items
# if re-running on whole mailbox, and Conversations contact group check
# to avoid alerting on manually started conversation threads
# that still contain an 'alerting' subject.

if allof(
  not header :list [
    "from",
    "to",
    "X-Original-To"
  ] ":addrbook:personal?label=Conversations",
  anyof (
    # exclude all statements, unless annual
    not header :comparator "i;unicode-casemap" :regex "Subject" ".*(^|[^a-zA-Z0-9])statement(s)?([^a-zA-Z0-9]|$).*", 
    header :comparator "i;unicode-casemap" :regex "Subject" ".*(^|[^a-zA-Z0-9])annual([^a-zA-Z0-9]|$).*"
  ),
  anyof(
    # exclude tips, unless flagged as important
    not header :comparator "i;unicode-casemap" :regex "Subject" ".*(^|[^a-zA-Z0-9])tip(s)?([^a-zA-Z0-9]|$).*",
    header :comparator "i;unicode-casemap" :regex "Subject" ".*(^|[^a-zA-Z0-9])important([^a-zA-Z0-9]|$).*"
  ),
  anyof(
    # exclude appointment bookings (go to Paper Trail), unless cancelled or rescheduled
    not header :comparator "i;unicode-casemap" :regex "Subject" [
      {{inline filters/shared/appointments.txt}}
    ],
    header :comparator "i;unicode-casemap" :regex "Subject" ".*(^|[^a-zA-Z0-9])(cancel|reschedul).*"
  ),
  not header :comparator "i;unicode-casemap" :regex "subject" [
    ".*(^|[^a-zA-Z0-9])(associate|report).*id([^a-zA-Z0-9]|$).*", # Amazon associates reports
    ".*(^|[^a-zA-Z0-9])bill.*review([^a-zA-Z0-9]|$).*", # exclude "your bill is ready for review"
    ".*(^|[^a-zA-Z0-9])get started([^a-zA-Z0-9]|$).*",
    ".*(^|[^a-zA-Z0-9])Fidelity Alerts: EFT([^a-zA-Z0-9]|$).*",
    {{inline filters/shared/conversations.txt}}
]) {

  # ALERTS - rate changes
  # Public Storage - "your monthly rate has changed". Needs action, so never expires.
  # Comes before reviews, which would take "rate" as a request to rate something.
  if header :comparator "i;unicode-casemap" :regex "Subject" [
    ".*(^|[^a-zA-Z0-9])rates? (adjust(ed|ment)|chang(e|ed|es|ing)|has|have|increas(e|ed|es|ing)|is|are|notice|will)([^a-zA-Z0-9]|$).*"
  ] {
    fileinto "alerts";
    if string :comparator "i;ascii-numeric" :value "ge" "${received_julian_day}" "${migration_julian_day}" {
      fileinto "needs admin";
      fileinto "inbox";
    }
    stop;
  }

  # ALERTS - reviews, basket prompts
  # Although these are generally wanted, we surface them as alerts so we can unsubscribe and delete.
  # Expire on a longer horizon than cart reminders and marketing noise below,
  # to leave time to actually do the unsubscribe.
  if allof(
    not header :comparator "i;unicode-casemap" :regex "Subject" [
      ".*(^|[^a-zA-Z0-9])activity([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])credit([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])feedback sports    ([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])information([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])interest([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])savings([^a-zA-Z0-9]|$).*"
    ],
    header :comparator "i;unicode-casemap" :regex "Subject" [
      ".*(^|[^a-zA-Z0-9])feedback([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])rat(e|ing)([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])review(ing|s)?([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])tell us([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])waiting for you([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])your experience with your([^a-zA-Z0-9]|$).*"
    ]
  ) {
    expire "day" "${review_alerts_expiry_days}";
    fileinto "expiring";
    fileinto "alerts";
    if string :comparator "i;ascii-numeric" :value "ge" "${received_julian_day}" "${migration_julian_day}" {
      fileinto "needs admin";
      fileinto "inbox";
    }
    stop;
  }

  # ALERTS - cart reminders and form confirmations (expire after 7 days)
  if header :comparator "i;unicode-casemap" :regex "Subject" [
    ".*(^|[^a-zA-Z0-9])cart.*(expir|wait|left|miss|forget|abandon)([^a-zA-Z0-9]|$).*",
    ".*(^|[^a-zA-Z0-9])we saved your([^a-zA-Z0-9]|$).*",
    ".*(^|[^a-zA-Z0-9])still in your cart([^a-zA-Z0-9]|$).*",
    ".*(^|[^a-zA-Z0-9])you left something behind([^a-zA-Z0-9]|$).*",
    ".*(^|[^a-zA-Z0-9])don't (let|miss|forget)([^a-zA-Z0-9]|$).*",
    ".*(^|[^a-zA-Z0-9])we (got|received) your (email|message|request)([^a-zA-Z0-9]|$).*"
  ] {
    expire "day" "${non_critical_alerts_expiry_days}";
    fileinto "expiring";
    fileinto "alerts";
    if string :comparator "i;ascii-numeric" :value "ge" "${received_julian_day}" "${migration_julian_day}" {
      fileinto "needs admin";
      fileinto "inbox";
    }
    stop;
  }

  # ALERTS - marketing noise (surface to unsubscribe, then expire)
  if header :comparator "i;unicode-casemap" :regex "subject" [
      ".*(^|[^a-zA-Z0-9])webinar([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])webcast([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])register now([^a-zA-Z0-9]|$).*"
    ] {
    expire "day" "${non_critical_alerts_expiry_days}";
    fileinto "expiring";
    fileinto "alerts";
    if string :comparator "i;ascii-numeric" :value "ge" "${received_julian_day}" "${migration_julian_day}" {
      fileinto "needs admin";
      fileinto "inbox";
    }
    stop;
  }

  # ALERTS - reminders
  # Only useful until the thing they remind about has happened, so surface then expire.
  if header :comparator "i;unicode-casemap" :regex "Subject" [
    ".*(^|[^a-zA-Z0-9])(remind(er)?|upcoming).*(appointment|booking|reservation|trip)([^a-zA-Z0-9]|$).*",
    ".*(^|[^a-zA-Z0-9])(appointment|booking|reservation|trip).*(almost here|coming up|is on|starts? (at|in|soon)|today|tomorrow|upcoming)([^a-zA-Z0-9]|$).*"
  ] {
    expire "day" "${non_critical_alerts_expiry_days}";
    fileinto "expiring";
    fileinto "alerts";
    if string :comparator "i;ascii-numeric" :value "ge" "${received_julian_day}" "${migration_julian_day}" {
      fileinto "inbox";
    }
    stop;
  }

  # ALERTS - single words
  if allof(
    not header :comparator "i;unicode-casemap" :regex [
      "Subject",
      "From",
      "To",
      "X-Simplelogin-Original-From",
      "X-Simplelogin-Envelope-To"
    ] [
      ".*(^|[^a-zA-Z0-9])event([^a-zA-Z0-9]|$).*", # exclude Eventbrite Visa meeting invites
      ".*(^|[^a-zA-Z0-9])issue [0-9]+([^a-zA-Z0-9]|$).*", # excluding newsletter issues
      ".*(amazon|lyft|uber).*", # these cancellations can go to Paper Trail
      ".*(^|[^a-zA-Z0-9])ending in([^a-zA-Z0-9]|$).*", # not 'account ending in'
      ".*(^|[^a-zA-Z0-9])safestor policy (auto-)?renew(al|ed)([^a-zA-Z0-9]|$).*", # safestor monthly renewals can go to Paper Trail
      ".*sign up.*" # asking you to sign up for text alerts
    ],
    # sole words sufficient to indicating attention is needed
    header :comparator "i;unicode-casemap" :regex "Subject" [
      ".*(^|[^a-zA-Z0-9])action([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])alert(s|ed|ing)?([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])can('?t| ?not)([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])cancell?(ed|ing)?([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])chang(e|ed|ing)([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])connect(e|ed|ing)?([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])could[n ']n?o?'?t([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])credit(s)?([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])decision([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])did you mean([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])disclosure(s)?([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])dispute([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9-])end(s|ing)([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])expir(y|ed|es|ing|ation)([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])fail([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])fee(s)?([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])hold([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])impact(ed)?([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])important([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])issue([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])multiple([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])new message([^a-zA-Z0-9]|$).*",
      # traveling mailbox - item has been received and scanned, not just received
      ".*(^|[^a-zA-Z0-9])traveling mailbox: new mail([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])(new|you|now).*owner([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])outstanding([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])primary([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])pricing([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])reactivate(d)?([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])reschedule(d)?([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])remind(er)?([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])remove(d)?([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])requir([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])renew(al|ing)?([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])reversal([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])review([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])revision([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])safety([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])sensitive([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])service[^a-zA-Z0-9].*[^a-zA-Z0-9]end([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])tr(y|ied|ing)([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])unable([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])unusual([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])urgent([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])were(n'?t| not)([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])will not([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])won'?t([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])visas?([^a-zA-Z0-9]|$).*"
    ]
  ) {
    fileinto "alerts";
    if string :comparator "i;ascii-numeric" :value "ge" "${received_julian_day}" "${migration_julian_day}" {
      fileinto "inbox";
    }
    stop;
  }

  # ALERTS - requiring action
  # These are most likely appearing while you're actively working;
  # Expire in case they weren't deleted at the time.

  if anyof(
    header :comparator "i;unicode-casemap" :regex "subject" 
    [
      ".*(^|[^a-zA-Z0-9])access code([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])code: [0-9]{4,}([^a-zA-Z0-9]|$).*",  # Monarch code: 234324
      ".*(^|[^a-zA-Z0-9])(confirm|verify) your.*(purchase|order|payment|transaction)([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])pin code([^a-zA-Z0-9]|$).*",  # 'Pin code for order status check'
      ".*(^|[^a-zA-Z0-9])your code([^a-zA-Z0-9]|$).*",  # "Here is your code" (don't add your to main limbs, too broad)
      ".*(^|[^a-zA-Z0-9])sign in ?to([^a-zA-Z0-9]|$).*",  # email login links
      ".*(^|[^a-zA-Z0-9])(log|sign)[ -]?(in|on) code([^a-zA-Z0-9]|$).*",  # Netflix "Your sign-in code"
      ".*(^|[^a-zA-Z0-9])(magic|secure) link([^a-zA-Z0-9]|$).*"  # "Your secure link to Claude.ai is here"
    ],
    allof(
      header :comparator "i;unicode-casemap" :regex "subject" [
        ".*(^|[^a-zA-Z0-9])account([^a-zA-Z0-9]|$).*",
        ".*(^|[^a-zA-Z0-9])autopay([^a-zA-Z0-9]|$).*",
        ".*(^|[^a-zA-Z0-9])browser([^a-zA-Z0-9]|$).*",
        ".*card.*", # allows for Mastercard®
        ".*(^|[^a-zA-Z0-9])code([^a-zA-Z0-9]|$).*",
        ".*(^|[^a-zA-Z0-9])device([^a-zA-Z0-9]|$).*",
        ".*(^|[^a-zA-Z0-9])email([^a-zA-Z0-9]|$).*",
        ".*(^|[^a-zA-Z0-9])link([^a-zA-Z0-9]|$).*",
        ".*(^|[^a-zA-Z0-9])log[ -]?in([^a-zA-Z0-9]|$).*",
        ".*(^|[^a-zA-Z0-9])pass(code|key|word)([^a-zA-Z0-9]|$).*",
        ".*(^|[^a-zA-Z0-9])profile([^a-zA-Z0-9]|$).*",
        ".*(^|[^a-zA-Z0-9])rent payment([^a-zA-Z0-9]|$).*",
        ".*(^|[^a-zA-Z0-9])sign[ -][io]n([^a-zA-Z0-9]|$).*"
      ],
      header :comparator "i;unicode-casemap" :regex "subject" [
        ".*(^|[^a-zA-Z0-9])activat(e|ed|ion)([^a-zA-Z0-9]|$).*",
        ".*(^|[^a-zA-Z0-9])add(ed|ing)?([^a-zA-Z0-9]|$).*",
        ".*(^|[^a-zA-Z0-9])approve(d)?([^a-zA-Z0-9]|$).*",
        ".*(^|[^a-zA-Z0-9])authenticat(e|ed|ion)([^a-zA-Z0-9]|$).*",
        ".*(^|[^a-zA-Z0-9])chang(e|ed|ing)([^a-zA-Z0-9]|$).*",
        ".*(^|[^a-zA-Z0-9])confirm(ed|ing)?([^a-zA-Z0-9]|$).*",
        ".*(^|[^a-zA-Z0-9])identification([^a-zA-Z0-9]|$).*", # "Your Requested Online Banking Identification Code"
        ".*(^|[^a-zA-Z0-9])linked([^a-zA-Z0-9]|$).*", # "now linked in your account" versus download link
        ".*(^|[^a-zA-Z0-9])log(ged | |-)?in([^a-zA-Z0-9]|$).*", # allows for 'login code' or 'link to login', but not 'code' here as too broad
        ".*(^|[^a-zA-Z0-9])one[ -]time([^a-zA-Z0-9]|$).*",
        ".*(^|[^a-zA-Z0-9])new([^a-zA-Z0-9]|$).*",
        ".*(^|[^a-zA-Z0-9])set up([^a-zA-Z0-9]|$).*",
        ".*(^|[^a-zA-Z0-9])single[ -]use([^a-zA-Z0-9]|$).*",
        ".*(^|[^a-zA-Z0-9])ready([^a-zA-Z0-9]|$).*",
        ".*(^|[^a-zA-Z0-9])reset([^a-zA-Z0-9]|$).*",
        ".*(^|[^a-zA-Z0-9])update(d|ing)([^a-zA-Z0-9]|$).*", # not update, need action
        ".*(^|[^a-zA-Z0-9])verif(y|ied|ication)([^a-zA-Z0-9]|$).*"
      ]
    )
  ) {
    if not header :comparator "i;unicode-casemap" :regex "subject" [
      ".*(^|[^a-zA-Z0-9])statement([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])tax(ed|able|ation)?([^a-zA-Z0-9]|$).*",
      ".*(^|[^a-zA-Z0-9])welcome([^a-zA-Z0-9]|$).*"
    ] {
      expire "day" "${non_critical_alerts_expiry_days}";
      fileinto "expiring";
    }
    fileinto "alerts";
    if string :comparator "i;ascii-numeric" :value "ge" "${received_julian_day}" "${migration_julian_day}" {
      fileinto "inbox";
    }
    stop;
  }
}