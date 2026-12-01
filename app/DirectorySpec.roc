## These are the tests of `Directory`: one namespace for humans, agents
## and channels, with each name refused when any kind has taken it in any
## case; the order of the refusals; the users and channels it holds,
## changed through it; and the place a channel's name or a DM's pair
## names.
import Admin
import ChannelName
import Channels
import Directory
import Place
import Sample
import UserId
import UserPair
import Users

DirectorySpec :: [].{}

## The channel named `text`, which a test's always is.
channel_name : Str -> ChannelName
channel_name = |text|
	ChannelName.from_str(text) ?? crash "DirectorySpec: a test's channel name is one"

admin : Admin
admin = Sample.admin

## The sample directory with an empty channel, `plans`.
with_plans : Directory
with_plans = (
	Sample.directory.create_channel({
		by: admin,
		name: channel_name("plans"),
	}) ?? crash "DirectorySpec: plans is free"
).directory

## Zed is id 1 of another directory, so no human of the sample's.
zed : Users.Human
zed =
	(Directory.with_founder(Sample.name("Zed")).users().user(UserId.chat_owner) ?? crash "DirectorySpec: Zed is id 1")
		.as_human()
		?? crash "DirectorySpec: Zed is a human"

## The id and name of who `text` would be, added as a human to
## `directory`, or why not.
human_added : Directory, Str -> Try((Str, Str), [Full, NameTaken])
human_added = |directory, text|
	directory.add_human(Sample.name(text)).map_ok(
		|grown| (grown.user.id().to_str(), grown.user.name().to_str()),
	)

# A new human's account: the next id, in the default channel, as the
# directory now says too.
## Zoe's new account takes id 4 and puts her in the default channel.
expect {
	made =
		Sample.with_default_channel(Sample.directory).add_new_human(Sample.name("Zoe"))
			?? crash "DirectorySpec: Zoe's name is free"
	stored =
		made.directory.channels().channel(Channels.default_name)
			?? crash "DirectorySpec: the default channel is there"
	made.user.id().to_str() == "4"
		and made.channel == stored
		and made.channel.members_bytes() == "1\n4\n".to_utf8()
}
# Refused as a human is, and when there is no default channel.
## A new human named Steve in another case is refused (`NameTaken`).
expect
	Sample.with_default_channel(Sample.directory).add_new_human(Sample.name("steve")).map_ok(|_| {})
		== Err(NameTaken)

## With no default channel, a new human is refused (`NoDefaultChannel`).
expect Sample.directory.add_new_human(Sample.name("Zoe")).map_ok(|_| {}) == Err(NoDefaultChannel)

## The id and name of who `name` would be, added to `directory` as an
## agent of `owner`, or why not.
agent_added : Directory,
{ name : Str, owner : Users.Human } -> Try(
	(Str, Str),
	[NoSuchOwner, Full, NameTaken],
)
agent_added = |directory, { name, owner }|
	directory.add_agent({ name: Sample.name(name), owner }).map_ok(
		|grown| (grown.user.id().to_str(), grown.user.name().to_str()),
	)

## The name of the channel `text` would be, created in `directory`, or why
## not.
channel_created : Directory, Str -> Try(Str, [NameTaken])
channel_created = |directory, text|
	directory.create_channel({
		by: admin,
		name: channel_name(text),
	}).map_ok(|grown| grown.channel.name().to_str())

# Steve starts every directory, a human, id 1, and no channels; his name
# is taken from the start.
## A new directory holds its founder alone, and no channels.
expect {
	founded = Directory.with_founder(Sample.name("Steve Howell"))
	founded.users().to_list().map(|u| u.name().to_str()) == ["Steve Howell"]
		and founded.channels().to_list() == []
}

## The founder's name, in another case, is taken from the start.
expect human_added(
	Directory.with_founder(Sample.name("Steve Howell")),
	"steve howell",
) == Err(NameTaken)
# A user joins at the users' next id, a human or an agent.
## A new human takes the next id, 4.
expect human_added(Sample.directory, "Damian") == Ok(("4", "Damian"))

## A new agent takes the next id, 4, too.
expect agent_added(
	Sample.directory,
	{ name: "LC", owner: Sample.human("Steve") },
) == Ok(("4", "LC"))
# A name taken by a human or an agent, in any case, is refused; a name
# that differs by more than case is not.
## A user's name in any case is refused to a new human.
expect
	[
		"Apoorva",
		"apoorva",
		"APOORVA",
		"CC",
		"cC",
		"sTEVE",
	].all(|text| human_added(Sample.directory, text) == Err(NameTaken))

## A name one letter longer than Apoorva's is free.
expect human_added(Sample.directory, "Apoorvaa") == Ok(("4", "Apoorvaa"))

## A name one letter shorter than Apoorva's is free.
expect human_added(Sample.directory, "Apoorv") == Ok(("4", "Apoorv"))

## A name that differs from CC's by a space is free.
expect human_added(Sample.directory, "C C") == Ok(("4", "C C"))

## An agent can't take a human's name in another case.
expect agent_added(
	Sample.directory,
	{ name: "apoorva", owner: Sample.human("Steve") },
) == Err(NameTaken)
# A channel's name is in the same namespace: a user can't take it, in any
# case, and a channel can't take a user's or another channel's.
## A new human can't take a channel's name in any case.
expect ["plans", "Plans", "PLANS"].all(|text| human_added(with_plans, text) == Err(NameTaken))

## An agent can't take a channel's name in another case.
expect agent_added(with_plans, { name: "Plans", owner: Sample.human("Steve") }) == Err(NameTaken)

## A name that only starts as a channel's does is free.
expect human_added(with_plans, "Plansy") == Ok(("4", "Plansy"))

## A channel can't take a user's name in any case.
expect
	["Steve", "steve", "apoorva", "cc"].all(
		|text| channel_created(Sample.directory, text) == Err(NameTaken),
	)

## A channel can't take another channel's exact name.
expect channel_created(with_plans, "plans") == Err(NameTaken)

## A channel can't take another channel's name in another case.
expect channel_created(with_plans, "Plans") == Err(NameTaken)

## A name no user or channel has is free for a channel.
expect channel_created(with_plans, "general") == Ok("general")
# An agent's owner must be one of the directory's humans.
## An owner from another directory is refused (`NoSuchOwner`).
expect agent_added(Sample.directory, { name: "Bot", owner: zed }) == Err(NoSuchOwner)
# The order of refusals, on a directory with no id left: the owner, then
# `Full`, then the name. A name that is taken is not reached.
## With no id left, the owner is asked first, then `Full`, then the name.
expect {
	almost = Sample.directory_with_ids_left(1)
	full =
		(almost.add_human(Sample.name("Last")) ?? crash "DirectorySpec: the last id is free")
			.directory
	steve = Sample.human("Steve")
	[
		(human_added(almost, "Last"), Ok(("65535", "Last"))),
		(human_added(full, "Zoë"), Err(Full)),
		(human_added(full, "Steve"), Err(Full)),
		(agent_added(full, { name: "Bot", owner: steve }), Err(Full)),
		(agent_added(full, { name: "Steve", owner: steve }), Err(Full)),
		(agent_added(full, { name: "Bot", owner: zed }), Err(NoSuchOwner)),
		(agent_added(full, { name: "Steve", owner: zed }), Err(NoSuchOwner)),
	].all(|(answer, expected)| answer == expected)
}
# Members change through the directory, as its channels change them.
## A member added and then removed through the directory.
expect {
	admitted = with_plans.add_member({
		by: admin,
		channel: channel_name("plans"),
		member: Sample.user("CC"),
	}) ?? crash "DirectorySpec: CC joins plans"
	removed = admitted.remove_member({
		by: admin,
		channel: channel_name("plans"),
		member: Sample.user("CC"),
	}) ?? crash "DirectorySpec: CC leaves plans"
	plans_members = |directory|
		directory.channels().channel(channel_name("plans"))
			.map_ok(|channel| channel.members().map(UserId.to_str))
	plans_members(admitted) == Ok(["3"]) and plans_members(removed) == Ok([])
}

## Adding to a channel that doesn't exist is refused (`NoSuchChannel`).
expect
	with_plans.add_member({
		by: admin,
		channel: channel_name("general"),
		member: Sample.steve,
	})
		== Err(NoSuchChannel)

## Removing someone who is not a member is refused (`NotMember`).
expect
	with_plans.remove_member({
		by: admin,
		channel: channel_name("plans"),
		member: Sample.steve,
	})
		== Err(NotMember)

## Removing from a channel that doesn't exist is refused (`NoSuchChannel`).
expect
	with_plans.remove_member({
		by: admin,
		channel: channel_name("general"),
		member: Sample.steve,
	})
		== Err(NoSuchChannel)

## Adding a member twice is refused (`AlreadyMember`).
expect {
	admitted = with_plans.add_member({
		by: admin,
		channel: channel_name("plans"),
		member: Sample.steve,
	}) ?? crash "DirectorySpec: Steve joins plans"
	admitted.add_member({
		by: admin,
		channel: channel_name("plans"),
		member: Sample.steve,
	})
		== Err(AlreadyMember)
}

# A member who is no user of the directory is refused as `from_stored`
# refuses them (`UnknownMember`, naming the channel): a filler of the
# crowded sample is id 4, which the sample doesn't hold.
## A member who is no user of the directory is refused (`UnknownMember`).
expect {
	stranger =
		Sample.crowded_directory(1).users().user(UserId.from_str("4") ?? crash "DirectorySpec: an id")
			?? crash "DirectorySpec: the crowded sample has id 4"
	with_plans.add_member({
		by: admin,
		channel: channel_name("plans"),
		member: stranger,
	})
		== Err(UnknownMember(channel_name("plans")))
}

## The sample directory with Helper (4), Apoorva's agent.
with_apoorvas_agent : Directory
with_apoorvas_agent =
	(Sample.directory.add_agent({ name: Sample.name("Helper"), owner: Sample.human("Apoorva") }) ?? crash "DirectorySpec: Helper's name is free")
		.directory

# Releasing the founder, or an agent's owner, is refused as `Users.from_stored`
# refuses the files it would leave: no founder (`NoFounder`), and an agent
# whose owner is no human (`BadOwner`, naming the agent).
## Releasing the founder is refused (`NoFounder`).
expect
	Sample.directory.release_humans([Sample.human("Steve")]).map_ok(|_| {})
		== Err(NoFounder)

## Releasing an agent's owner is refused (`BadOwner`, naming the agent).
expect
	with_apoorvas_agent.release_humans([Sample.human("Apoorva")]).map_ok(|_| {})
		== Err(BadOwner(UserId.from_str("4") ?? crash "DirectorySpec: an id"))

## Releasing a human who owns no agent leaves the rest whole.
expect
	Sample.directory.release_humans([Sample.human("Apoorva")]).map_ok(
		|released| released.directory.users().to_list().map(|user| user.id().to_str()),
	)
		== Ok(["1", "3"])

## The place `named` names in `with_plans`, as its folder's name, or why
## there is none.
place_named : [Channel(ChannelName), Dm(UserPair)] -> Try(Str, [NoSuchChannel, NoSuchHuman])
place_named = |named| with_plans.place(named).map_ok(Place.to_str)

## The pair `low` and `high` spell, which a test's always do.
pair : Str -> UserPair
pair = |text| UserPair.from_str(text) ?? crash "DirectorySpec: a test's pair is one"

# A place: a channel it holds, and a DM of two humans or one human's own;
# no such channel, and a DM with an agent (CC, 3) or nobody (4) in it.
## A channel the directory holds is a place.
expect place_named(Channel(channel_name("plans"))) == Ok("plans")

## A channel it doesn't hold is `NoSuchChannel`.
expect place_named(Channel(channel_name("other"))) == Err(NoSuchChannel)

## A DM of two humans is a place.
expect place_named(Dm(pair("1_2"))) == Ok("1_2")

## A human's DM with themself is a place.
expect place_named(Dm(pair("2_2"))) == Ok("2_2")

## A DM with an agent or with nobody is `NoSuchHuman`.
expect
	["1_3", "3_3", "1_4", "4_4"].all(|text| place_named(Dm(pair(text))) == Err(NoSuchHuman))

## Apoorva renamed `text` in `directory`: her id and her name after, and
## then whether her old name, `Apoorva`, is free to a new human; or why not.
apoorva_renamed : Directory,
Str -> Try(
	(Str, Str, Str),
	[NameTaken, NameReserved, NameTooClose, NoSuchHuman],
)
apoorva_renamed = |directory, text| {
	done = directory.rename_human({ human: Sample.human("Apoorva"), name: Sample.name(text) })?
	freed =
		match human_added(done.directory, "Apoorva") {
			Ok(_) => "Apoorva free"
			Err(_) => "Apoorva taken"
		}
	Ok((done.human.id().to_str(), done.human.as_user().name().to_str(), freed))
}

# A human renamed keeps their id, and the name they leave is free again; a
# new name another user or a channel has, in any case, is refused; their
# own name in another case is theirs to take, and so it stays taken.
## Apoorva renamed Debbie keeps id 2 and frees her old name.
expect apoorva_renamed(Sample.directory, "Debbie") == Ok(("2", "Debbie", "Apoorva free"))

## Apoorva renamed in another case keeps her old name taken.
expect apoorva_renamed(Sample.directory, "APOORVA") == Ok(("2", "APOORVA", "Apoorva taken"))

## Apoorva renamed to her own name keeps it.
expect apoorva_renamed(Sample.directory, "Apoorva") == Ok(("2", "Apoorva", "Apoorva taken"))

## A name another user has, in any case, is refused (`NameTaken`).
expect [
	"Steve",
	"steve",
	"cc",
].all(|text| apoorva_renamed(Sample.directory, text) == Err(NameTaken))

## A channel's name, in any case, is refused (`NameTaken`).
expect ["plans", "PLANS"].all(|text| apoorva_renamed(with_plans, text) == Err(NameTaken))

## After a rename, the new name is taken and the old one finds no one.
expect {
	done = Sample.directory.rename_human({
		human: Sample.human("Apoorva"),
		name: Sample.name("Debbie"),
	}) ?? crash "DirectorySpec: Debbie is free"
	human_added(done.directory, "debbie") == Err(NameTaken)
		and done.directory.users().user_by_name(Sample.name("Debbie")).map_ok(|user| user.id().to_str())
			== Ok("2")
		and done.directory.users().user_by_name(Sample.name("Apoorva")).map_ok(|_| {})
			== Err(NoSuchUser)
}
# A human of another directory is none of this one's.
## A human of another directory can't be renamed (`NoSuchHuman`).
expect Sample.directory.rename_human({
	human: zed,
	name: Sample.name("Debbie"),
}).map_ok(|_| {}) == Err(NoSuchHuman)
