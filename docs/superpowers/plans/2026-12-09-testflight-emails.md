# Plan: stop TestFlight's "ready to test" emails

Status: ready (2026-12-09). Todo: "Stop TestFlight's "ready to test" emails".

## Why

Apple emails every tester each time a build finishes processing ("… is now available to test").
Tom and Julie both get one per upload, and uploads will become routine (the 60-day re-upload in
the backlog plan).

## How it works

- The email setting is per tester, per app, and lives only in the TestFlight app on the
  tester's phone. App Store Connect has no switch for it, and no API sets it for someone else.
- Push notifications are a separate switch on the same screen.

## Steps (each person, once, on their own phone)

1. Open the **TestFlight** app.
2. Tap **Coffee Scheduler**. Builds before 24 may still show "irish coffee keeper"; it is the
   same app.
3. Scroll down to **Email Notifications** and turn it off.
4. Optional: leave **Push Notifications** on to still hear about new builds, or turn it off too.

Tom: own phone. Julie: her phone, with Tom.

## Test

The next upload sends no email to either address. The TestFlight app still offers the update.

## ECHO

Nothing ECHO watches changes. No heads-up.

## Docs cleanup

`README.md`'s TestFlight paragraph: one line saying tester emails are off and how to turn them
back on. Then close the todo item and prune this plan.
