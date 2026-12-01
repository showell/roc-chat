## A window is a stretch of time that starts at a moment and lasts a length:
## the minute a user's messages are counted over (`MessageRate`), the fifteen
## minutes of a client's failed device codes (`DeviceCodeLimit`), the day of
## GitHub sign-ups (`SignUpLimits`). The one question a window answers is
## whether it has ended at a moment, so a limit can't ask whether a moment is
## outside it. It fails closed: a window ends only once a whole length has
## passed since it started, so a clock that steps back never ends one.
import Seconds
import Timestamp

Window :: { started : Timestamp, length : Seconds }.{

	## The window that starts at `started` and lasts `length`.
	of : { started : Timestamp, length : Seconds } -> Window
	of = |{ started, length }| Window.({ started, length })

	## Whether the window has ended at `now`: a whole length has passed since
	## it started. A `now` before its start has not ended it.
	has_ended : Window, Timestamp -> Bool
	has_ended = |Window.({ started, length }), now| now.seconds_since(started).is_at_least(length)
}

# ── tests
## A minute's window that starts at second 1,000.
minute_from_1000 : Window
minute_from_1000 = Window.of({ started: Timestamp.at_second(1_000), length: Seconds.of(60) })

## A window that has just started has not ended.
expect !minute_from_1000.has_ended(Timestamp.at_second(1_000))

## A window has not ended at its length's last second.
expect !minute_from_1000.has_ended(Timestamp.at_second(1_059))

## A window has ended exactly at its length.
expect minute_from_1000.has_ended(Timestamp.at_second(1_060))

## A window has ended past its length.
expect minute_from_1000.has_ended(Timestamp.at_second(5_000))

## A clock that steps back before the window's start has not ended it.
expect !minute_from_1000.has_ended(Timestamp.at_second(999))

## A clock that steps back a whole length or more before the start has not ended it.
expect !minute_from_1000.has_ended(Timestamp.at_second(0))
