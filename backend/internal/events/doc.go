// Package events delivers what changed to the open screens: the publisher
// the services call after a change, and the hub that holds the live
// WebSocket connections (GET /api/v1/live) and delivers to them.
//
// A service publishes a Message to an Audience: one session, one member, or
// a whole household. The hub delivers it to every matching connection, the
// one that caused the change included. Its registry is keyed by household
// first, and every audience names its household, so delivery cannot cross
// from one household to another.
//
// Delivery is in-process. With several instances the Publisher would go
// through a shared channel; the services hold the interface and would not
// change.
//
// The browser sends no application messages: any data frame from it closes
// the connection. Each connection has a bounded send queue (a client too
// slow to drain it is dropped), is pinged on a timer, and checks its session
// again on a timer through the service (SessionChecker), which renews it as
// a request does. When the hub's Run context is cancelled, every connection is closed
// with the "going away" code.
package events
