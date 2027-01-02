# Accepted breaks of the contract

Only the owner adds a line to this file. Anyone else who needs one asks the owner.

`mise run lint:contract` compares `api/openapi.yaml` with the contract of the newest release and refuses a change that
breaks a released app or a released server. A line here lets one such change pass.

Lines stand under a heading that names the release they are measured against, such as `## Since v1.2.3`. Only the
heading of the newest release counts: after the next release, its old lines have no effect and stay as a record.

A line is one bullet, on one line: the method, the path and the words of the check, then the reason, then who decided and
when. The live messages have the method and path `GET /live-message`. For example:

```
- POST /api/v1/things added the success response with the status `202`. Reason: why there is no other way. Decided by: the owner, 2027-01-31.
```
