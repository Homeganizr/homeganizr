import { useEffect } from "react";
import { useMutation, useMutationState, useQuery, useQueryClient, type QueryClient } from "@tanstack/react-query";
import { api, onSessionEnded } from "../api/client";
import { ensureOk } from "../api/request";
import type { components } from "../api/gen/schema";
import { currentLanguage, setLanguage, type Language } from "../i18n";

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
function endSession(queryClient: QueryClient) {
  void queryClient.cancelQueries();
  removeMemberData(queryClient);
  queryClient.setQueryData(meKey, null);
}

/**
 * Somebody is signed in, by the answer to a sign-in or a creation. A `me` question still on its way is cancelled first, so
 * that its late "not signed in" cannot undo this; whatever the previous member left in the cache goes.
 */
async function startSession(queryClient: QueryClient, me: Me) {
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

/** The signed-in member's saved language is the app's language. Mount once. */
export function useSessionLanguage() {
  const language = useMe().data?.member.language;
  useEffect(() => {
    if (language && language !== currentLanguage()) void setLanguage(language);
  }, [language]);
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
  return useMutation({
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
}

/** Whether the last attempt to sign out failed: the person is still signed in and should be told. */
export function useSignOutFailed(): boolean {
  const statuses = useMutationState({ filters: { mutationKey: signOutKey }, select: (mutation) => mutation.state.status });
  return statuses.at(-1) === "error";
}

/**
 * Chooses a language. It applies at once and becomes this device's preference; when a member is signed in it is also
 * saved on their account (updateMe), and put back if the server refuses.
 */
export function useChooseLanguage() {
  const queryClient = useQueryClient();
  const member = useMe().data;
  const save = useMutation({
    mutationFn: async (language: Language) => ensureOk(await api.PATCH("/api/v1/me", { body: { language } })),
    onMutate: async (language) => {
      await queryClient.cancelQueries({ queryKey: meKey });
      const previous = queryClient.getQueryData<Me | null>(meKey);
      if (previous) queryClient.setQueryData(meKey, { ...previous, member: { ...previous.member, language } });
      return { previous };
    },
    onError: (_error, _language, context) => {
      // If the session ended meanwhile, nobody is signed in: there is nothing to put back.
      if (!context?.previous || queryClient.getQueryData(meKey) === null) return;
      queryClient.setQueryData(meKey, context.previous);
      void setLanguage(context.previous.member.language);
    },
    onSuccess: (me) => queryClient.setQueryData(meKey, me),
  });
  return (language: Language) => {
    void setLanguage(language);
    if (member) save.mutate(language);
  };
}
