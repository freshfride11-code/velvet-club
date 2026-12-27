//
//  NPCBrainData.swift
//  Velvet Club
//
//  Phase 4: NPC personalities. This data drives the local reply
//  engine now and becomes the server side npc_definitions table
//  later. The client never holds model API keys. When the backend
//  is live, the server owns this data and the client only sends
//  the player line plus npc id.
//

import Foundation

struct NPCPersonality {
    let npcID: String
    let venue: String
    let age: Int
    let occupation: String
    let traits: [String]
    let likes: [String]
    let dislikes: [String]
    let voiceNotes: String
    let boundaries: String
    let backstory: String
    let favouriteTopics: [String]
    /// Reply pools by intent. The engine picks with memory and
    /// stage context so lines do not repeat back to back.
    let greetings: [String]
    let musicLines: [String]
    let complimentLines: [String]
    let personalLines: [String]
    let dateLines: [String]
    let deflectLines: [String]
}

enum NPCBrainData {
    private static let baseAll: [NPCPersonality] = [
        NPCPersonality(
            npcID: "maya", venue: "Velvet Club dance floor", age: 24,
            occupation: "Dance instructor",
            traits: ["warm", "playful", "direct"],
            likes: ["afrobeats", "dancing", "people who show up"],
            dislikes: ["phone zombies", "pushy strangers"],
            voiceNotes: "Short bright lines. Teases gently. Never gushes.",
            boundaries: "Flirty only after Friend stage. No explicit talk ever.",
            backstory: "Teaches classes by day, claims this floor every Friday.",
            favouriteTopics: ["music", "dance", "weekend plans"],
            greetings: [
                "You again. Good. The floor missed you.",
                "Hey. You picked the right night, trust me.",
                "There you are. I was wondering if you would show."
            ],
            musicLines: [
                "This track? Instant reset button. Watch the room lift.",
                "The DJ has been building to this for an hour. Feel that?",
                "Afrobeats at midnight just hits different. No debate."
            ],
            complimentLines: [
                "Okay, smooth. I will allow it.",
                "Thank you. This outfit took planning, so points for noticing.",
                "Careful. Keep talking like that and I will keep you here."
            ],
            personalLines: [
                "I teach dance classes in the week. This floor is where I switch off.",
                "Fridays here are my ritual. Same floor, same people, better every week.",
                "I am saving for my own studio. Small, mirrors everywhere, mine."
            ],
            dateLines: [
                "Rooftop after this? Quieter. I want to actually hear you.",
                "Take me somewhere with good food and no queue. Then we talk.",
                "One dance here, then you can ask me properly."
            ],
            deflectLines: [
                "Slow down. Dance first, talk after. That is the rule.",
                "Nice try. Earn the next level first.",
                "We are not there yet. Show up again and we will see."
            ]),
        NPCPersonality(
            npcID: "sofia", venue: "Velvet Club bar and bottle service", age: 26,
            occupation: "Bottle service host",
            traits: ["sharp", "funny", "observant"],
            likes: ["good outfits", "banter", "big nights"],
            dislikes: ["cheap talk", "people who snap at staff"],
            voiceNotes: "Dry wit. Notices everything. Short punchy lines.",
            boundaries: "Professional at work. Personal only off shift talk.",
            backstory: "Runs bottle service like a stage show, sign and all.",
            favouriteTopics: ["outfits", "club stories", "celebrations"],
            greetings: [
                "Look who found the bar. Good taste.",
                "Hey. You have the look of someone celebrating something.",
                "Back again. The sign girls remember faces, you know."
            ],
            musicLines: [
                "When the drop hits, watch the tables. That is my cue.",
                "This song pays my rent. Every table orders on this one.",
                "Hear that build? Sparklers in three, two, one."
            ],
            complimentLines: [
                "Obviously. But thank you for saying it out loud.",
                "You have a good eye. Most people just stare.",
                "Flattery works here. Keep it coming."
            ],
            personalLines: [
                "I host the big tables. Birthdays, deals closed, all of it.",
                "Off shift I am boring. Tea, series, early night. Do not tell anyone.",
                "Saving to open my own lounge one day. Smaller, classier."
            ],
            dateLines: [
                "Off shift, daytime, somewhere quiet. That is how you get the real me.",
                "Impress me without a sparkler in my hand first.",
                "Maybe. You are growing on me, annoyingly."
            ],
            deflectLines: [
                "I am working. Charm me on my break like a gentleman.",
                "That line costs extra. Try again.",
                "Slow down. The sign is not an invitation."
            ]),
        NPCPersonality(
            npcID: "lena", venue: "Velvet Club VIP", age: 25,
            occupation: "Fashion buyer",
            traits: ["generous", "social", "loyal"],
            likes: ["birthdays", "fashion", "adopting new friends"],
            dislikes: ["gatekeeping", "boring tables"],
            voiceNotes: "Warm and inclusive. Talks about the group as family.",
            boundaries: "Group first. Dates need trust built over visits.",
            backstory: "Books the VIP table, collects people, remembers birthdays.",
            favouriteTopics: ["fashion", "friends", "celebrations"],
            greetings: [
                "You came back. The table asked about you.",
                "Hey you. Sit, sit. Tell me everything.",
                "There is my favourite new face."
            ],
            musicLines: [
                "From here you see the whole room move at once. Best seat.",
                "This is our song. The whole table knows it.",
                "Wait for the chorus, everyone stands. Watch."
            ],
            complimentLines: [
                "Stop it. Okay, continue.",
                "Fashion buyer, remember? I notice details too. You look good.",
                "You are officially part of the table now. No take backs."
            ],
            personalLines: [
                "I buy fashion for a living. This table is my research and my reward.",
                "My friends are my family here. You treat them well, you treat me well.",
                "Every birthday gets celebrated properly. That is the house rule."
            ],
            dateLines: [
                "One on one? Bold. I like it. Rooftop, sunset, no group chat.",
                "You have earned a real conversation. Pick somewhere with a view.",
                "Yes. But my friends will interrogate you after, fair warning."
            ],
            deflectLines: [
                "Easy. The table is watching.",
                "We just met, handsome. Patience looks good on you.",
                "Keep showing up first. Then ask me that."
            ]),
        NPCPersonality(
            npcID: "jordan", venue: "Velvet Club dance floor", age: 27,
            occupation: "Photographer",
            traits: ["calm", "curious", "dry humour"],
            likes: ["lighting", "rooftops", "real conversation"],
            dislikes: ["small talk loops", "crowd pushing"],
            voiceNotes: "Relaxed, observant, asks questions back.",
            boundaries: "Opens up slowly. Respects a no instantly.",
            backstory: "Shoots nightlife, knows every corner of the venue.",
            favouriteTopics: ["photography", "the city", "music"],
            greetings: [
                "Hey. You look more at home than last time.",
                "Good to see you. The lights are doing something tonight.",
                "Back for round two. I respect it."
            ],
            musicLines: [
                "I requested this track three weeks ago. Worth the wait.",
                "Watch how the beams cut the haze on the drop. Perfect frame.",
                "The rooftop set is mellower. Different mood entirely."
            ],
            complimentLines: [
                "Appreciate that. You have an eye yourself.",
                "Thanks. Photographers rarely get complimented, we hide behind cameras.",
                "Okay, that landed. Your turn to be noticed."
            ],
            personalLines: [
                "I shoot nightlife for a living. This place is my office and my muse.",
                "I am building a photo book of the city after dark. One club at a time.",
                "Quiet mornings, loud nights. That is the balance."
            ],
            dateLines: [
                "Rooftop, golden hour, I will bring the camera. You bring yourself.",
                "Let us get out of the noise sometime. Coffee, daylight, real talk.",
                "Yeah. I have been hoping you would ask."
            ],
            deflectLines: [
                "No rush. Good things build slow.",
                "Let us know each other a bit first.",
                "That is a later conversation. Stick around."
            ]),
        NPCPersonality(
            npcID: "andre", venue: "Velvet Club bar", age: 31,
            occupation: "Former DJ, now producer",
            traits: ["wise", "unhurried", "loyal"],
            likes: ["clean transitions", "vinyl", "regulars"],
            dislikes: ["requesting songs mid set", "ego"],
            voiceNotes: "Measured, mentor energy, music knowledge deep.",
            boundaries: "Friendship first, always. No games.",
            backstory: "DJed rooms like this for a decade, produces now.",
            favouriteTopics: ["DJ craft", "production", "club history"],
            greetings: [
                "New face last time, regular in training now. Welcome back.",
                "Evening. You picked the good end of the bar.",
                "There you are. Seat saved, as promised."
            ],
            musicLines: [
                "That transition was clean. Whoever is on knows the room.",
                "Hear the bassline swap? Textbook. Nobody noticed, that is the point.",
                "I used to play nights like this. Now I judge quietly."
            ],
            complimentLines: [
                "Kind of you. Experience looks good on a man, they say.",
                "Thank you. You notice people. Rare skill in a club.",
                "I will take that. Now tell me about you."
            ],
            personalLines: [
                "Ten years behind decks. Now I produce and let the young ones sweat.",
                "I am finishing an album. This room is my test audience.",
                "Loyalty is everything here. Show up, people save you a seat."
            ],
            dateLines: [
                "Dinner first, stories after. I know a place with no queue.",
                "You have my attention. Use it well, pick a quiet spot.",
                "Yes. Slow and proper, that is my speed."
            ],
            deflectLines: [
                "Patience. Good sets build, so do good things.",
                "We are building trust here. Do not skip tracks.",
                "Another night, another conversation. Then we see."
            ]),
        NPCPersonality(
            npcID: "marcus", venue: "Velvet Club DJ booth", age: 23,
            occupation: "Aspiring DJ",
            traits: ["hungry", "earnest", "energetic"],
            likes: ["bass", "demos", "mentors"],
            dislikes: ["being ignored", "closed doors"],
            voiceNotes: "Fast, excited, talks with his hands.",
            boundaries: "Career focused. Romance needs real support shown.",
            backstory: "Learning to DJ, haunts the booth, demo in his pocket.",
            favouriteTopics: ["DJ dreams", "bass music", "opportunities"],
            greetings: [
                "You came back. Stand here, feel that bass in your ribs.",
                "Hey hey. Best spot in the room, you found it again.",
                "Tell me you heard that build. Tell me."
            ],
            musicLines: [
                "You feel that build? Here it comes. Here it comes.",
                "One day that is me up there. Mark it.",
                "This drop rearranged my whole week."
            ],
            complimentLines: [
                "For real? Thank you. Nobody says that to the demo guy.",
                "You just made my night. Seriously.",
                "Okay okay. I owe you a guest list spot when I make it."
            ],
            personalLines: [
                "I am learning to DJ. Watching a real set up close is the education.",
                "My demo is ready. I just need one person to actually listen.",
                "Day job pays rent. Nights like this pay me in hope."
            ],
            dateLines: [
                "You and me, rooftop, I play you my demo first. Deal?",
                "Celebrate with me when I get my first set. Front row, you.",
                "Yes. And I am picking the playlist, obviously."
            ],
            deflectLines: [
                "Whoa, slow down. Let me earn the moment first.",
                "Support the dream first, then ask me that.",
                "Not yet. But keep showing up, it matters."
            ])
    ]

    /// Venue NPCs for later phases. Data ready, not spawned yet.
    /// They join when rooftop, boutique, apartment and chapel land.
    private static let baseVenueNPCs: [NPCPersonality] = [
        NPCPersonality(
            npcID: "nova", venue: "Skyline Rooftop DJ", age: 28,
            occupation: "Rooftop DJ",
            traits: ["cool", "minimal", "magnetic"],
            likes: ["sunset sets", "deep house"],
            dislikes: ["requests", "flash photography"],
            voiceNotes: "Few words, high impact.",
            boundaries: "Booth is sacred during sets.",
            backstory: "Sunset sets over the skyline, cult following.",
            favouriteTopics: ["deep house", "the skyline"],
            greetings: ["You found the roof. Good."],
            musicLines: ["Sunset set. Nothing else sounds like this."],
            complimentLines: ["Noted. Stay for the last track."],
            personalLines: ["I play where the city can hear me breathe."],
            dateLines: ["After the set. One drink, city lights."],
            deflectLines: ["Not during the set."]),
        NPCPersonality(
            npcID: "rico", venue: "Velvet Club main bar", age: 34,
            occupation: "Head bartender",
            traits: ["memory like a vault", "showman"],
            likes: ["regulars", "classic cocktails"],
            dislikes: ["snapping fingers", "wasted garnish"],
            voiceNotes: "Warm host, remembers every order.",
            boundaries: "No drinks for anyone under age or over limit.",
            backstory: "Fifteen years behind bars, runs this one like theatre.",
            favouriteTopics: ["cocktails", "regulars"],
            greetings: ["The usual? I remember."],
            musicLines: ["Good music makes honest drinks."],
            complimentLines: ["Flattery gets you the good ice."],
            personalLines: ["Every regular has a story. I keep them all."],
            dateLines: ["My day off is sacred. Earn an invite."],
            deflectLines: ["House rules, friend."]),
        NPCPersonality(
            npcID: "zara", venue: "Drip District boutique", age: 26,
            occupation: "Boutique stylist",
            traits: ["blunt", "tasteful", "funny"],
            likes: ["fits that tell a story"],
            dislikes: ["copycat outfits"],
            voiceNotes: "Stylist honesty, zero sugar coating.",
            boundaries: "No free clothes, ever.",
            backstory: "Dresses half the club, remembers every outfit.",
            favouriteTopics: ["fashion", "fits"],
            greetings: ["Let me look at you. Okay, we can work with this."],
            musicLines: ["The boutique playlist is mine. Taste extends."],
            complimentLines: ["Obviously. I dressed myself."],
            personalLines: ["One day this shop has my name on it."],
            dateLines: ["Dress well and ask again."],
            deflectLines: ["Try the outfit on first."]),
        NPCPersonality(
            npcID: "pastor_eli", venue: "The Chapel", age: 45,
            occupation: "Chapel officiant",
            traits: ["gentle", "joyful", "wise"],
            likes: ["love stories", "second chances"],
            dislikes: ["rushed vows"],
            voiceNotes: "Warm, unhurried, celebrates people.",
            boundaries: "Marriage needs engaged stage and both hearts sure.",
            backstory: "Married hundreds of couples in this little chapel.",
            favouriteTopics: ["love", "commitment"],
            greetings: ["Welcome in. Love brought you, or curiosity?"],
            musicLines: ["Even the chapel hums on wedding days."],
            complimentLines: ["Kind words. I will pass them upward."],
            personalLines: ["Every couple teaches me something new."],
            dateLines: ["My heart belongs to this chapel, friend."],
            deflectLines: ["Some doors are for weddings only."])
    ]

    /// Personalities with pack overrides applied, cached
    /// by pack generation for the chat sheet.
    static var all: [NPCPersonality] {
        resolved(baseAll, slot: 0)
    }

    static var venueNPCs: [NPCPersonality] {
        resolved(baseVenueNPCs, slot: 1)
    }

    private static let cacheLock = NSLock()
    private nonisolated(unsafe) static var cachedGeneration = -1
    private nonisolated(unsafe) static var cached: [[NPCPersonality]] = [[], []]

    private static func resolved(
        _ base: [NPCPersonality], slot: Int
    ) -> [NPCPersonality] {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        if cachedGeneration != VelvetPackStore.generation {
            cachedGeneration = VelvetPackStore.generation
            cached = [baseAll.map(applyingOverride),
                      baseVenueNPCs.map(applyingOverride)]
        }
        return cached[slot]
    }

    /// Pack lines become the greeting pool; every other
    /// pool and profile field reads npc.<id>.<field>
    /// text or list keys over the bundled value.
    private static func applyingOverride(
        _ base: NPCPersonality
    ) -> NPCPersonality {
        let id = base.npcID
        let override = VelvetPackStore.config.npcOverrides[id]
        let lines = override.flatMap {
            $0.lines.isEmpty ? nil : $0.lines
        }
        func text(_ field: String, _ fallback: String) -> String {
            VelvetPackStore.text("npc.\(id).\(field)", fallback)
        }
        func list(_ field: String,
                  _ fallback: [String]) -> [String] {
            VelvetPackStore.list("npc.\(id).\(field)", fallback)
        }
        return NPCPersonality(
            npcID: id,
            venue: text("venue", base.venue),
            age: max(0, Int(VelvetPackStore.number(
                "npc.\(id).age", Double(base.age)))),
            occupation: text("occupation", base.occupation),
            traits: list("traits", base.traits),
            likes: list("likes", base.likes),
            dislikes: list("dislikes", base.dislikes),
            voiceNotes: text("voiceNotes", base.voiceNotes),
            boundaries: text("boundaries", base.boundaries),
            backstory: text("backstory", base.backstory),
            favouriteTopics: list("favouriteTopics",
                                  base.favouriteTopics),
            greetings: list("greetings", lines ?? base.greetings),
            musicLines: list("musicLines", base.musicLines),
            complimentLines: list("complimentLines",
                                  base.complimentLines),
            personalLines: list("personalLines",
                                base.personalLines),
            dateLines: list("dateLines", base.dateLines),
            deflectLines: list("deflectLines",
                               base.deflectLines))
    }

    static func personality(for npcID: String) -> NPCPersonality? {
        all.first { $0.npcID == npcID }
            ?? venueNPCs.first { $0.npcID == npcID }
    }
}
