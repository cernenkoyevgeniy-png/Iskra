# ISKRA SPORT — events safety model

The Moscow pilot supports only public sports activities proposed by a user. Every proposal stays private until a designated adult operator verifies the venue and supervision requirements and the server-side publication gate is enabled.

## Publication gates
- Every user submission starts with status \`pending\`; it is never visible in the public schedule until approved.
- A database-owner-controlled safety record must name one responsible adult operator, mark that operator as verified, and explicitly enable event publication. Its default state is closed.
- The designated adult operator must also have the trusted moderator role. Other moderators cannot view the event review queue or approve proposals.
- The designated adult cannot approve their own submission.
- Approval requires two explicit attestations: the named venue is a public sports facility, and a responsible adult/coach has independently confirmed supervision and participation.
- Approval is blocked when fewer than 12 hours remain before the event. New proposals must be at least 12 hours ahead and within 90 days.
- The backend limits an account to three event proposals per rolling 24-hour period.
- Until a trusted adult operator is formally assigned and publication is explicitly enabled by the database owner, the public event list returns no events and event registration is blocked. Client-side checkboxes cannot activate this gate.

## Location and identity minimization
- The launch city is fixed to Moscow.
- The form stores the public facility name plus district/metro area, not a street address, private residence, precise coordinates, phone number, or social handle.
- Server-side validation rejects common address, URL, handle, and phone-number patterns across every public text field.
- Event cards expose an aggregate registration count and whether the current user is registered. They do not expose participant names, profile links, or a public attendee roster.
- Event registration data is accessible only through narrowly scoped server-side functions. There is no client-selectable attendee-list RPC.
- Event tables have RLS enabled and no direct client grants. Every exposed RPC is a SECURITY INVOKER wrapper over a private SECURITY DEFINER implementation with an empty search_path.

## Important operational dependency
The software cannot independently authenticate a coach, club, facility, or adult supervisor. A real adult operator must be directly verified outside the app and formally assigned by a trusted database owner. The assigned operator must perform venue and supervision checks independently and maintain an escalation process. Until that is staffed, keep publishing disabled; do not approve or advertise in-person activity.
