import { queryOptions, useMutation, useMutationState, useQuery, useQueryClient, type QueryClient } from "@tanstack/react-query";
import { api } from "../api/client";
import { ensureOk } from "../api/request";
import type { components } from "../api/gen/schema";
import { setLanguage, type Language } from "../i18n";
import { publicKey, removeMemberQueries, sessionKey } from "../lib/queryKeys";
import { useSingleShot } from "../lib/useSingleShot";
import { clearPendingLanguage, readPendingLanguage, writePendingLanguage } from "./pendingLanguage";

export type Me = components["schemas"]["Me"];

export const sessionKeys = {
  /** The one place that knows who is signed in: the member and their household, or null when nobody is. */
  me: sessionKey("me"),
  /** Whether this deployment lets anyone create a household (the operator can close it). Needs no session. */
  householdCreation: publicKey("any", "household-creation"),
  /** Set (to true) when the person chose to sign out, so that signing in again does not send them back to where they were. */
  signedOut: sessionKey("signed-out"),
};

/** Mutation keys, so that a screen can say when a request failed and the language save is one request wherever it starts. */
export const sessionMutationKeys = {
  signOut: ["sign-out"] as const,
  saveLanguage: ["save-language"] as const,
};

/** `signal` lets the question be cancelled: an answer that arrives after a sign-in must not undo it. */
export const meQuery = () =>
  queryOptions({
    queryKey: sessionKeys.me,
    queryFn: async ({ signal }): Promise<Me | null> => {
      const res = await api.GET("/api/v1/me", { signal });
      if (res.response.status === 401) return null;
      return ensureOk(res);
    },
    staleTime: 60_000,
    retry: false,
  });

export const householdCreationQuery = () =>
  queryOptions({
    queryKey: sessionKeys.householdCreation,
    queryFn: async () => ensureOk(await api.GET("/api/v1/household-creation")),
    retry: false,
  });

/** Who is signed in. `data` is null when nobody is, undefined while it is being asked. */
export function useMe() {
  return useQuery(meQuery());
}

export function useHouseholdCreation() {
  return useQuery(householdCreationQuery());
}

/** Asks again whether household creation is open (it closed since the screen was drawn). */
export function useRefreshHouseholdCreation() {
  const queryClient = useQueryClient();
  return () => void queryClient.invalidateQueries({ queryKey: sessionKeys.householdCreation });
}

/** Nobody is signed in any more: drop everything the last member could see and remember it. */
export function endSession(queryClient: QueryClient) {
  clearPendingLanguage(); // one member's unsaved choice must never reach the next account
  void queryClient.cancelQueries();
  removeMemberQueries(queryClient);
  queryClient.setQueryData(sessionKeys.me, null);
}

/**
 * The server says this member's own record changed (the live message `me.updated`): it replaces the `me` entry, so
 * the language follows. A choice of this device that the server has not confirmed yet still wins, so the message is
 * kept from putting the old language back; one that equals the message is confirmed, and forgotten. The message that
 * this device's own change causes carries what the cache already holds, and changes nothing.
 */
export function applyMeUpdated(queryClient: QueryClient, me: Me) {
  const current = queryClient.getQueryData<Me | null>(sessionKeys.me);
  if (!current || current.member.id !== me.member.id) return; // nobody, or somebody else: this message is not for what is shown
  const pending = readPendingLanguage();
  if (pending && pending.member === me.member.id) {
    if (pending.language !== me.member.language) {
      queryClient.setQueryData(sessionKeys.me, { ...me, member: { ...me.member, language: pending.language } });
      return;
    }
    if (queryClient.isMutating({ mutationKey: sessionMutationKeys.saveLanguage }) === 0) clearPendingLanguage();
  }
  queryClient.setQueryData(sessionKeys.me, me);
}

/**
 * Somebody is signed in, by the answer to a sign-in or a creation. A `me` question still on its way is cancelled first, so
 * that its late "not signed in" cannot undo this; whatever the previous member left in the cache goes.
 */
async function startSession(queryClient: QueryClient, me: Me) {
  clearPendingLanguage();
  await queryClient.cancelQueries({ queryKey: sessionKeys.me });
  removeMemberQueries(queryClient);
  queryClient.removeQueries({ queryKey: sessionKeys.signedOut });
  queryClient.setQueryData(sessionKeys.me, me);
}

/** Whether the last sign-out was the person's own choice. */
export function useSignedOutOnPurpose(): boolean {
  const queryClient = useQueryClient();
  return queryClient.getQueryData(sessionKeys.signedOut) === true;
}

/**
 * Saves the member's language on their account (updateMe) and applies it at once. Until the server confirms, the
 * choice is remembered on the device as pending; a refusal puts the old language back and forgets it. The request is
 * sent with `keepalive`, so that closing or reloading the page does not cancel it; with no answer at all (offline) the
 * choice stays pending and is sent again on the next load.
 */
export function useSaveLanguage() {
  const queryClient = useQueryClient();
  return useMutation({
    mutationKey: sessionMutationKeys.saveLanguage,
    mutationFn: async (language: Language) => ensureOk(await api.PATCH("/api/v1/me", { body: { language }, keepalive: true })),
    onMutate: async (language) => {
      await queryClient.cancelQueries({ queryKey: sessionKeys.me });
      const previous = queryClient.getQueryData<Me | null>(sessionKeys.me);
      if (previous) {
        writePendingLanguage({ member: previous.member.id, language });
        queryClient.setQueryData(sessionKeys.me, { ...previous, member: { ...previous.member, language } });
      }
      return { previous };
    },
    onError: (error, _language, context) => {
      // No answer reached us: the choice may still arrive or be sent again later, so it stays as it is.
      if (!(error instanceof Error) || error.name === "TypeError" || error.name === "AbortError") return;
      // If the session ended meanwhile, nobody is signed in: there is nothing to put back.
      if (!context?.previous || queryClient.getQueryData(sessionKeys.me) === null) return;
      clearPendingLanguage();
      queryClient.setQueryData(sessionKeys.me, context.previous);
      void setLanguage(context.previous.member.language);
    },
    onSuccess: (me, language) => {
      // The answer came after the session ended or another member signed in: the `me` query is the record of who is
      // signed in, and this answer is about someone else.
      const current = queryClient.getQueryData<Me | null>(sessionKeys.me);
      if (!current || current.member.id !== me.member.id) return;
      // A later choice is still on its way: it, not this older answer, is the member's language now.
      const pending = readPendingLanguage();
      if (pending && pending.language !== language) return;
      clearPendingLanguage();
      queryClient.setQueryData(sessionKeys.me, me);
    },
  });
}

export function useSignIn() {
  const queryClient = useQueryClient();
  return useMutation({
    mutationFn: async (credentials: { email: string; password: string }) =>
      ensureOk(await api.POST("/api/v1/session", { body: credentials })),
    onSuccess: (me) => startSession(queryClient, me),
  });
}

/** Creates a household and its first member; the answer signs that person in, like signing in does. */
export function useCreateHousehold() {
  const queryClient = useQueryClient();
  return useMutation({
    mutationFn: async (household: components["schemas"]["CreateHouseholdRequest"]) =>
      ensureOk(await api.POST("/api/v1/households", { body: household })),
    onSuccess: (me) => startSession(queryClient, me),
  });
}

export function useSignOut() {
  const queryClient = useQueryClient();
  const once = useSingleShot();
  const mutation = useMutation({
    mutationKey: sessionMutationKeys.signOut,
    mutationFn: async () => {
      const res = await api.DELETE("/api/v1/session");
      if (!res.response.ok) throw new Error(`sign-out failed (${res.response.status})`);
    },
    onSuccess: () => {
      // Nothing watches this flag, so it would be collected after five minutes; it lasts until the next sign-in.
      queryClient.setQueryDefaults(sessionKeys.signedOut, { gcTime: Infinity });
      queryClient.setQueryData(sessionKeys.signedOut, true);
      endSession(queryClient);
    },
  });
  // One press, one request. A failure is shown by useSignOutFailed.
  const mutate = () => void once(() => mutation.mutateAsync().catch(() => undefined));
  return { ...mutation, mutate };
}

/** Whether the last attempt to sign out failed: the person is still signed in and should be told. */
export function useSignOutFailed(): boolean {
  const statuses = useMutationState({ filters: { mutationKey: sessionMutationKeys.signOut }, select: (mutation) => mutation.state.status });
  return statuses.at(-1) === "error";
}
