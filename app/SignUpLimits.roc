## This module holds the two limits on new accounts, and decides each with
## no effects. Sign-up by GitHub is open to anyone, so without them a script
## with many GitHub accounts could fill the chat's ids and its disk before
## its owner heard of it.
##
## - At most `github_sign_ups_per_day_most` accounts are made by GitHub
##   sign-up in any 24 hours, server-wide. Each one made is remembered in
##   the server's memory, one key a slot (`slot_keys`), so a
##   restart forgets the window and allows that many again; the second limit
##   still holds.
## - At most `accounts_most` accounts in all, humans and agents together,
##   for every way an account is made, an invite's included
##   (`Directory.add_new_human`).
##
## Either refuses with `paused_words`, and the route that refuses logs
## `paused_log_line`, so the server's owner hears of it.
import Seconds
import Timestamp
import Users
import Window

SignUpLimits :: [].{

	## The most accounts GitHub sign-up makes in any 24 hours: a small
	## group's growth on a good day, and few enough that a flood is a day's
	## nuisance the owner can clean up by hand.
	github_sign_ups_per_day_most : U64
	github_sign_ups_per_day_most = 20

	## The most accounts in all: far past a small group, and far below what
	## the disk, the ids (`UserId`) and a directory read on every request
	## bear.
	accounts_most : U64
	accounts_most = 2000

	## The window GitHub sign-ups are counted over.
	github_sign_up_window : Seconds
	github_sign_up_window = Seconds.of(24 * 60 * 60)

	## What a refused sign-up or invite says.
	paused_words : Str
	paused_words = "Sign-ups are paused for now; please try again later."

	## The line the server's log gets for a refusal: which limit was reached.
	paused_log_line : [DayFull, ChatFull] -> List(U8)
	paused_log_line = |limit|
		match limit {
			DayFull => "sign-ups paused: ${github_sign_ups_per_day_most.to_str()} GitHub sign-ups in the last 24 hours".to_utf8()
			ChatFull => "sign-ups paused: ${accounts_most.to_str()} accounts, the most".to_utf8()
		}

	## Whether `users` has room for one more account.
	check_room : Users -> Try({}, [ChatFull])
	check_room = |users| room_for(users.to_list().len())

	## The keys the server's memory holds the GitHub sign-ups' seconds
	## under, one a slot.
	slot_keys : List(List(U8))
	slot_keys =
		List.repeat({}, SignUpLimits.github_sign_ups_per_day_most)
			.map_with_index(|{}, slot| "github-sign-up/${slot.to_str()}".to_utf8())

	## The slot a GitHub sign-up at `now` takes, among `slots` in key order,
	## each when its last sign-up was: the first never used, else the
	## oldest, while that one's window has ended; else `DayFull`.
	slot_for_sign_up : List([NeverUsed, UsedAt(Timestamp)]), Timestamp -> Try(List(U8), [DayFull])
	slot_for_sign_up = |slots, now| {
		uses = slots.map_with_index(|used, index| { index, used })
		match uses.first() {
			Err(ListWasEmpty) => crash "SignUpLimits.slot_for_sign_up: one slot a key, and some keys"
			Ok(first) => {
				oldest = uses.drop_first(1).fold(first, older_slot)
				if is_free(oldest.used, now) {
					Ok(SignUpLimits.slot_keys.get(oldest.index) ?? crash "SignUpLimits: one key a slot")
				} else {
					Err(DayFull)
				}
			}
		}
	}
}

## Whether a slot `used` so is free at `now`: never used, or the window
## its last sign-up started has ended.
is_free : [NeverUsed, UsedAt(Timestamp)], Timestamp -> Bool
is_free = |used, now|
	match used {
		NeverUsed => Bool.True
		UsedAt(at) => {
			window = Window.of({ started: at, duration: SignUpLimits.github_sign_up_window })
			window.has_ended(now)
		}
	}

## Whether a slot used as `one` is strictly older than one used as `other`:
## used before it, or never used while `other` was.
is_older : [NeverUsed, UsedAt(Timestamp)], [NeverUsed, UsedAt(Timestamp)] -> Bool
is_older = |one, other|
	match (one, other) {
		(NeverUsed, NeverUsed) => Bool.False
		(NeverUsed, UsedAt(_)) => Bool.True
		(UsedAt(_), NeverUsed) => Bool.False
		(UsedAt(one_at), UsedAt(other_at)) => one_at.seconds_since(other_at).is_negative()
	}

## A slot by its place among the keys, and when it was last used.
SlotUse : { index : U64, used : [NeverUsed, UsedAt(Timestamp)] }

## Of `kept` and `slot`, the older; `kept` when they are as old.
older_slot : SlotUse, SlotUse -> SlotUse
older_slot = |kept, slot|
	if is_older(slot.used, kept.used) {
		slot
	} else {
		kept
	}

## Whether a chat of `count` accounts has room for one more.
room_for : U64 -> Try({}, [ChatFull])
room_for = |count|
	if count >= SignUpLimits.accounts_most {
		Err(ChatFull)
	} else {
		Ok({})
	}

# ── tests
## The slots as the memory would hold them: each second ago at `now`, or
## never used for none.
at_noon : Timestamp
at_noon = Timestamp.at_second(1_000_000)

slots_aged : List([Never, Ago(I64)]) -> List([NeverUsed, UsedAt(Timestamp)])
slots_aged = |ages|
	ages.map(
		|age|
			match age {
				Never => NeverUsed
				Ago(seconds) => UsedAt(Timestamp.at_second(1_000_000 - seconds))
			},
	)

key_of : U64 -> Try(List(U8), [DayFull])
key_of = |slot| Ok("github-sign-up/${slot.to_str()}".to_utf8())

## The slot a sign-up at noon takes, the slots aged as `ages` says.
slot_taken : List([Never, Ago(I64)]) -> Try(List(U8), [DayFull])
slot_taken = |ages| SignUpLimits.slot_for_sign_up(slots_aged(ages), at_noon)

## A day in seconds.
day : I64
day = 24 * 60 * 60

## There are twenty slot keys, one a slot.
expect SignUpLimits.slot_keys.len() == 20

## The first slot's key is `github-sign-up/0`.
expect SignUpLimits.slot_keys.first() == Ok("github-sign-up/0".to_utf8())

## The last slot's key is `github-sign-up/19`.
expect SignUpLimits.slot_keys.last() == Ok("github-sign-up/19".to_utf8())

## With no slot used, the first is taken.
expect slot_taken(List.repeat(Never, 20)) == key_of(0)

## A slot never used is taken before any used, the first of them.
expect {
	recent = List.repeat(Ago(9), 17)
	slot_taken(List.concat([Ago(5), Never, Never], recent)) == key_of(1)
}

## Twenty sign-ups in the window refuse the twenty-first.
expect slot_taken(List.repeat(Ago(60), 20)) == Err(DayFull)

## Twenty sign-ups refuse the twenty-first at the window's last second too.
expect slot_taken(List.repeat(Ago(day - 1), 20)) == Err(DayFull)

## Of the slots a whole window old, the oldest is taken.
expect {
	recent = List.repeat(Ago(60), 18)
	slot_taken(List.concat(recent, [Ago(day), Ago(day + 6 * 60 * 60)])) == key_of(19)
}

## A slot used exactly a window ago is free again.
expect slot_taken(List.repeat(Ago(60), 19).append(Ago(day))) == key_of(19)

## A chat under its most accounts has room for one more.
expect room_for(0) == Ok({}) and room_for(1999) == Ok({})

## A chat at or past its most accounts is full.
expect room_for(2000) == Err(ChatFull) and room_for(2001) == Err(ChatFull)

## A refused sign-up says sign-ups are paused.
expect SignUpLimits.paused_words == "Sign-ups are paused for now; please try again later."

## The log line for a full day names the day's most GitHub sign-ups.
expect {
	day_full = "sign-ups paused: 20 GitHub sign-ups in the last 24 hours"
	SignUpLimits.paused_log_line(DayFull) == day_full.to_utf8()
}

## The log line for a full chat names its most accounts.
expect SignUpLimits.paused_log_line(ChatFull) == "sign-ups paused: 2000 accounts, the most".to_utf8()
