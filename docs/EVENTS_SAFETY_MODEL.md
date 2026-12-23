# ISKRA SPORT — events safety model

The Moscow pilot supports only public sports activities proposed by a user and reviewed before publication.

## Publication gates
- Every user submission starts with status \`pending\`; it is never visible in the public schedule until a moderator approves it.
- Approval requires two explicit moderator attestations: the named venue is a public sports facility, and a responsible adult/coach has independently confirmed supervision and participation.
- Approval is blocked when fewer than 12 hours remain before the event. New proposals must be at least 12 hours ahead and within 90 days.
- The backend limits an account to three event proposals per rolling 24-hour period.

## Location and identity minimization
- The launch city is fixed to Moscow.
- The form stores the public facility name plus district/metro area, not a street address, private residence, precise coordinates, phone number, or social handle.
- Event cards expose an aggregate registration count and whether the current user is registered. They do not expose participant names, profile links, or a public attendee roster.
- Event registration data is accessible only through narrowly scoped server-side functions. There is no client-selectable attendee-list RPC.

## Important operational dependency
The software cannot independently authenticate a coach, club, facility, or adult supervisor. A real adult operator/moderator must perform those checks through an independent channel and maintain an escalation process before approving any in-person activity. Until that is staffed, keep all proposals pending and do not publish them.
