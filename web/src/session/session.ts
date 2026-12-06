import { useEffect } from "react";
import { useMutation, useMutationState, useQuery, useQueryClient, type QueryClient } from "@tanstack/react-query";
import { api, onSessionEnded } from "../api/client";
import { ensureOk } from "../api/request";
import type { components } from "../api/gen/schema";
import { currentLanguage, setLanguage, type Language } from "../i18n";
import { useSingleShot } from "../lib/useSingleShot";
import { clearPendingLanguage, readPendingLanguage, writePendingLanguage } from "./pendingLanguage";

export type Me = components["schemas"]["Me"];

/** The one place that knows who is signed in: the member and their household, or null when nobody is. */
export const meKey = ["me"] as const;
/** The sign-out request, so that a screen can say when it failed. */
const signOutKey = ["sign-out"] as const;
/** Set (to true) when the person chose to sign out, so that signing in again does not send them back to where they were. */
const signedOutKey = ["signed-out"] as const;

/** `signal` lets the question be cancelled: an answer that arrives after a sign-in must not undo it. */
async function fetchMe(signal?: AbortSignal): Promise<Me | null> {
  const res = await api.GET("/api/v1/me", { signal });
  if (res.response.status === 401) return null;
  return ensureOk(res);
}

/** Who is signed in. `data` is null when nobody is, undefined while it is being asked. */
export function useMe() {
  return useQuery({ queryKey: meKey, queryFn: ({ signal }) => fetchMe(signal), staleTime: 60_000, retry: false });
}

/** Whether this deployment lets anyone create a household (the operator can close it). Public: needs no session. */
export const householdCreationKey = ["household-creation"] as const;

export function useHouseholdCreation() {
  return useQuery({
    queryKey: householdCreationKey,
    queryFn: async () => ensureOk(await api.GET("/api/v1/household-creation")),
    retry: false,
  });
}

/** Everything that is not about who is signed in, or public: what a member could see, which another must not inherit. */
function removeMemberData(queryClient: QueryClient) {
  queryClient.removeQueries({
    predicate: (query) =>
      query.queryKey[0] !== meKey[0] && query.queryKey[0] !== signedOutKey[0] && query.queryKey[0] !== householdCreationKey[0],
  });
}

/** Nobody is signed in any more: drop everything the last member could see and remember it. */
export function endSession(queryClient: QueryClient) {
  clearPendingLanguage(); // one member's unsaved choice must never reach the next account
  void queryClient.cancelQueries();
  removeMemberData(queryClient);
  queryClient.setQueryData(meKey, null);
}

/**
 * The server says this member's own record changed (the live message `me.updated`): it replaces the `me` entry, so
 * the language follows. A choice of this device that the server has not confirmed yet still wins, so the message is
 * kept from putting the old language back; one that equals the message is confirmed, and forgotten. The message that
 * this device's own change causes carries what the cache already holds, and changes nothing.
 */
export function applyMeUpdated(queryClient: QueryClient, me: Me) {
  const current = queryClient.getQueryData<Me | null>(meKey);
  if (!current || current.member.id !== me.member.id) return; // nobody, or somebody else: this message is not for what is shown
  const pending = readPendingLanguage();
  if (pending && pending.member === me.member.id) {
    if (pending.language !== me.member.language) {
      queryClient.setQueryData(meKey, { ...me, member: { ...me.member, language: pending.language } });
      return;
    }
    if (queryClient.isMutating({ mutationKey: saveLanguageKey }) === 0) clearPendingLanguage();
  }
  queryClient.setQueryData(meKey, me);
}

/**
 * Somebody is signed in, by the answer to a sign-in or a creation. A `me` question still on its way is cancelled first, so
 * that its late "not signed in" cannot undo this; whatever the previous member left in the cache goes.
 */
async function startSession(queryClient: QueryClient, me: Me) {
  clearPendingLanguage();
  await queryClient.cancelQueries({ queryKey: meKey });
  removeMemberData(queryClient);
  queryClient.removeQueries({ queryKey: signedOutKey });
  queryClient.setQueryData(meKey, me);
}

/** Whether the last sign-out was the person's own choice. */
export function useSignedOutOnPurpose(): boolean {
  const queryClient = useQueryClient();
  return queryClient.getQueryData(signedOutKey) === true;
}

/** Listens for the server saying the session ended, on any request, and returns the person to sign-in. Mount once. */
export function useSessionWatcher() {
  const queryClient = useQueryClient();
  useEffect(() => onSessionEnded(() => endSession(queryClient)), [queryClient]);
}

/** The language save, so that the choice and the resumption after a reload are one and the same request. */
const saveLanguageKey = ["save-language"] as const;

/**
 * Saves the member's language on their account (updateMe) and applies it at once. Until the server confirms, the
 * choice is remembered on the device as pending; a refusal puts the old language back and forgets it. The request is
 * sent with `keepalive`, so that closing or reloading the page does not cancel it; with no answer at all (offline) the
 * choice stays pending and is sent again on the next load.
 */
function useSaveLanguage() {
  const queryClient = useQueryClient();
  return useMutation({
    mutationKey: saveLanguageKey,
    mutationFn: async (language: Language) => ensureOk(await api.PATCH("/api/v1/me", { body: { language }, keepalive: true })),
    onMutate: async (language) => {
      await queryClient.cancelQueries({ queryKey: meKey });
      const previous = queryClient.getQueryData<Me | null>(meKey);
      if (previous) {
        writePendingLanguage({ member: previous.member.id, language });
        queryClient.setQueryData(meKey, { ...previous, member: { ...previous.member, language } });
      }
      return { previous };
    },
    onError: (error, _language, context) => {
      // No answer reached us: the choice may still arrive or be sent again later, so it stays as it is.
      if (!(error instanceof Error) || error.name === "TypeError" || error.name === "AbortError") return;
      // If the session ended meanwhile, nobody is signed in: there is nothing to put back.
      if (!context?.previous || queryClient.getQueryData(meKey) === null) return;
      clearPendingLanguage();
      queryClient.setQueryData(meKey, context.previous);
      void setLanguage(context.previous.member.language);
    },
    onSuccess: (me, language) => {
      // The answer came after the session ended or another member signed in: the `me` query is the record of who is
      // signed in, and this answer is about someone else.
      const current = queryClient.getQueryData<Me | null>(meKey);
      if (!current || current.member.id !== me.member.id) return;
      // A later choice is still on its way: it, not this older answer, is the member's language now.
      const pending = readPendingLanguage();
      if (pending && pending.language !== language) return;
      clearPendingLanguage();
      queryClient.setQueryData(meKey, me);
    },
  });
}

/**
 * The signed-in member's saved language is the app's language, unless a choice of theirs is still pending on this
 * device (they left before the save arrived): that one wins, and is saved again. Mount once.
 */
export function useSessionLanguage() {
  const queryClient = useQueryClient();
  const { mutate: save } = useSaveLanguage();
  const member = useMe().data?.member;
  const memberId = member?.id;
  const language = member?.language;
  useEffect(() => {
    if (!memberId || !language) return;
    const pending = readPendingLanguage();
    const saving = queryClient.isMutating({ mutationKey: saveLanguageKey }) > 0;
    if (pending && pending.member !== memberId) clearPendingLanguage();
    else if (pending && pending.language !== language && !saving) return save(pending.language);
    else if (pending && !saving) clearPendingLanguage(); // the account already has it
    if (language !== currentLanguage()) void setLanguage(language);
  }, [memberId, language, queryClient, save]);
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
    mutationKey: signOutKey,
    mutationFn: async () => {
      const res = await api.DELETE("/api/v1/session");
      if (!res.response.ok) throw new Error(`sign-out failed (${res.response.status})`);
    },
    onSuccess: () => {
      // Nothing watches this flag, so it would be collected after five minutes; it lasts until the next sign-in.
      queryClient.setQueryDefaults(signedOutKey, { gcTime: Infinity });
      queryClient.setQueryData(signedOutKey, true);
      endSession(queryClient);
    },
  });
  // One press, one request. A failure is shown by useSignOutFailed.
  const mutate = () => void once(() => mutation.mutateAsync().catch(() => undefined));
  return { ...mutation, mutate };
}

/** Whether the last attempt to sign out failed: the person is still signed in and should be told. */
export function useSignOutFailed(): boolean {
  const statuses = useMutationState({ filters: { mutationKey: signOutKey }, select: (mutation) => mutation.state.status });
  return statuses.at(-1) === "error";
}

/**
 * Chooses a language. It applies at once and becomes this device's preference; when a member is signed in it is also
 * saved on their account, as described at useSaveLanguage.
 */
export function useChooseLanguage() {
  const member = useMe().data;
  const { mutate: save } = useSaveLanguage();
  return (language: Language) => {
    void setLanguage(language);
    if (member) save(language);
  };
}
