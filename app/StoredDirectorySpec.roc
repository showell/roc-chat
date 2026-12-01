## These are the tests of the directory as its files keep it (`Users`,
## `Channels`, `Directory`): every user and channel written out and read
## back the same, and each way the files can fail to be a directory
## refused by name.
import ChannelName
import Channels
import Directory
import Sample
import UserId
import Users

StoredDirectorySpec :: [].{}

## The sample directory's users, with the channel `team` of Steve and CC.
with_team : Directory
with_team = {
	team = ChannelName.from_str("team") ?? crash "StoredDirectorySpec: a channel's name"
	created = (
		Sample.directory.create_channel({
			by: Sample.admin,
			name: team,
		}) ?? crash "StoredDirectorySpec: team is free"
	).directory
	with_steve = created.add_member({
		by: Sample.admin,
		channel: team,
		member: Sample.steve,
	}) ?? crash "StoredDirectorySpec: Steve joins"
	with_steve.add_member({
		by: Sample.admin,
		channel: team,
		member: Sample.user("CC"),
	}) ?? crash "StoredDirectorySpec: CC joins"
}

## The users' account facts, as `AccountFiles` reads them.
accounts_of : Users -> List(Users.AccountFacts)
accounts_of = |users| users.to_list().map(Users.account_facts)

## The channels' members facts, as `DirectoryFiles` reads them.
channels_of : Channels -> List(Channels.ChannelFacts)
channels_of = |channels| channels.to_list().map(
	|channel| { name: channel.name(), members: channel.members_bytes() },
)

## The users the files hold, from `with_team`'s, with `counter`.
users_with : { counter : Str, accounts : List(Users.AccountFacts) } -> Try(Users, _)
users_with = |{ counter, accounts }| Users.from_stored({ counter: counter.to_utf8(), accounts })

## An account's files, as a test writes them.
account : {
	id : Str,
	name : Str,
	owner : [NoOwner, Owner(Str)],
} -> Users.AccountFacts
account = |{ id, name, owner }| {
	id: UserId.from_str(id) ?? crash "StoredDirectorySpec: an id",
	name: name.to_utf8(),
	owner: match owner {
		NoOwner => NoOwner
		Owner(text) => Owner(text.to_utf8())
	},
}

# Each user's files: a human's name and no owner; an agent's name and its
# owner's digits. The counter: the next id's digits and a line end.
## A human's account facts are its id, its name and no owner.
expect Users.account_facts(Sample.steve) == {
	id: UserId.chat_owner,
	name: "Steve".to_utf8(),
	owner: NoOwner,
}

## An agent's account facts carry its owner's digits.
expect Users.account_facts(Sample.user("CC")) == {
	id: Sample.user("CC").id(),
	name: "CC".to_utf8(),
	owner: Owner("1".to_utf8()),
}

## The counter file holds the next id's digits and a line end.
expect Sample.directory.users().counter_bytes() == "4\n".to_utf8()

## With one id left, the counter file holds the last id.
expect Sample.directory_with_ids_left(1).users().counter_bytes() == "65535\n".to_utf8()

## With every id spent, the counter file holds the number past the highest.
expect Sample.directory_with_ids_left(0).users().counter_bytes() == "65536\n".to_utf8()
# Written out and read back, in any order, the same users, the next id
# included; and the same directory.
## The users written out read back the same.
expect users_with({
	counter: "4\n",
	accounts: accounts_of(Sample.directory.users()),
}) == Ok(Sample.directory.users())

## The users read back the same in any order.
expect users_with({
	counter: "4\n",
	accounts: accounts_of(Sample.directory.users()).sort_with(|a, b| UserId.compare(b.id, a.id)),
}) == Ok(Sample.directory.users())

## Users with every id spent read back the same, still full.
expect {
	users = Sample.directory_with_ids_left(0).users()
	users.next_id() == Err(Full)
		and Users.from_stored({
			counter: users.counter_bytes(),
			accounts: accounts_of(users),
		}) == Ok(users)
}

## The directory written out reads back the same.
expect {
	channels =
		Channels.from_stored(channels_of(with_team.channels()))
			?? crash "StoredDirectorySpec: the channels read back"
	Directory.from_stored({ users: with_team.users(), channels }) == Ok(with_team)
}
# The counter may run ahead of the users, never behind or at them.
## A counter ahead of the users is kept as the next id.
expect users_with({
	counter: "9",
	accounts: accounts_of(Sample.directory.users()),
}).map_ok(|users| users.next_id().map_ok(UserId.to_str)) == Ok(Ok("9"))

## A counter at a user's id is behind; one that is no id after the first is bad.
expect [
	"3",
	"1",
	"0",
	"",
	"x",
	"65537",
	"-4",
].all(
	|counter| users_with({
		counter,
		accounts: accounts_of(Sample.directory.users()),
	}).map_ok(|_| {}) == Err(
		if counter == "3" {
			CounterBehind
		} else {
			BadCounter
		},
	),
)
# A name that is no name, and an owner that is no id, or no human here.
## An account whose name is no name is refused, naming the user.
expect
	users_with({
		counter: "3",
		accounts: [
			account({
				id: "1",
				name: "Steve",
				owner: NoOwner,
			}),
			account({
				id: "2",
				name: "R2D2",
				owner: NoOwner,
			}),
		],
	}).map_ok(|_| {})
		== Err(BadName(UserId.from_str("2") ?? crash "StoredDirectorySpec: an id"))

## An owner that is no id, or no human here, is refused, naming the agent.
expect
	["x", "0", "9", "2"].all(
		|owner|
			users_with({
				counter: "3",
				accounts: [
					account({
						id: "1",
						name: "Steve",
						owner: NoOwner,
					}),
					account({
						id: "2",
						name: "CC",
						owner: Owner(owner),
					}),
				],
			}).map_ok(|_| {})
				== Err(BadOwner(UserId.from_str("2") ?? crash "StoredDirectorySpec: an id")),
	)

## An owner's digits with a line end read as the owner.
expect
	users_with({
		counter: "3",
		accounts: [
			account({
				id: "1",
				name: "Steve",
				owner: NoOwner,
			}),
			account({
				id: "2",
				name: "CC",
				owner: Owner("1\n"),
			}),
		],
	}).map_ok(|users| users.to_list().len())
		== Ok(2)

## Two accounts with one id are refused, naming the id (`IdTaken`), the
## founder's id and a later one alike.
expect
	["1", "2"].all(
		|twice|
			users_with({
				counter: "3",
				accounts: [
					account({
						id: "1",
						name: "Steve",
						owner: NoOwner,
					}),
					account({
						id: "2",
						name: "CC",
						owner: Owner("1"),
					}),
					account({
						id: twice,
						name: "Bob",
						owner: NoOwner,
					}),
				],
			}).map_ok(|_| {})
				== Err(IdTaken(UserId.from_str(twice) ?? crash "StoredDirectorySpec: an id")),
	)
# No founder: none at all, or id 1 an agent.
## No accounts at all is no founder.
expect users_with({ counter: "2", accounts: [] }).map_ok(|_| {}) == Err(NoFounder)

## An agent at id 1 is no founder.
expect users_with({
	counter: "3",
	accounts: [
		account({
			id: "1",
			name: "Bot",
			owner: Owner("1"),
		}),
	],
}).map_ok(|_| {}) == Err(NoFounder)

## A human at id 2 alone is no founder.
expect users_with({
	counter: "3",
	accounts: [
		account({
			id: "2",
			name: "Steve",
			owner: NoOwner,
		}),
	],
}).map_ok(|_| {}) == Err(NoFounder)

## The channel `team` whose members file is `text`, read.
member_ids_of_members_file : Str -> Try(List(Str), _)
member_ids_of_members_file = |text| {
	team = ChannelName.from_str("team") ?? crash "StoredDirectorySpec: a channel's name"
	channels = Channels.from_stored([{ name: team, members: text.to_utf8() }])?
	Ok(channels.to_list().join_map(|channel| channel.members().map(UserId.to_str)))
}

# A members file: one id a line, lowest first; read with spaces off each
# line, blank lines and `#` lines skipped.
## A channel's members file holds one id a line, lowest first.
expect
	(with_team.channels().channel(ChannelName.from_str("team") ?? crash "a name") ?? crash "team")
		.members_bytes()
		== "1\n3\n".to_utf8()

## A members file reads one id a line.
expect member_ids_of_members_file("1\n3\n") == Ok(["1", "3"])

## A members file skips spaces, blank lines and `#` lines.
expect member_ids_of_members_file("# the team\n\n 3 \r\n1") == Ok(["1", "3"])

## An empty members file holds no members.
expect member_ids_of_members_file("") == Ok([])
# A line that is no id, or an id twice: the file is refused.
## A members file with a line that is no id, or an id twice, is refused.
expect {
	team = ChannelName.from_str("team") ?? crash "a name"
	[
		"1\n1\n",
		"x\n",
		"01\n",
		"1 # Steve\n",
		"0\n",
	].all(|text| member_ids_of_members_file(text).map_ok(|_| {}) == Err(BadMembers(team)))
}
# The directory: names one namespace across users and channels, and every
# member a user.
## A channel's member who is no user is refused, naming the channel.
expect {
	stray = ChannelName.from_str("team") ?? crash "a name"
	channels = Channels.from_stored([
		{ name: stray, members: "1\n9\n".to_utf8() },
	]) ?? crash "StoredDirectorySpec: the file is ids"
	Directory.from_stored({
		users: Sample.directory.users(),
		channels,
	}) == Err(UnknownMember(stray))
}

## A channel named as a user is refused (`NameTaken`).
expect {
	clash = ChannelName.from_str("cc") ?? crash "a name"
	channels = Channels.from_stored([
		{ name: clash, members: "1\n".to_utf8() },
	]) ?? crash "StoredDirectorySpec: the file is ids"
	Directory.from_stored({ users: Sample.directory.users(), channels }) == Err(NameTaken)
}

## The stored directory's owner is Steve.
expect Directory.from_stored({
	users: Sample.directory.users(),
	channels: Channels.empty,
}).map_ok(|directory| directory.chat_owner().as_user()) == Ok(Sample.steve)
