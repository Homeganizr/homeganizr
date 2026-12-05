import { useQuery } from "@tanstack/react-query";
import { api } from "./api/client";
import styles from "./Health.module.css";

/** A quiet footer line that proves the link to the API. */
export function Health() {
  const { data, error, isPending } = useQuery({
    queryKey: ["health"],
    queryFn: async () => {
      const res = await api.GET("/api/v1/health");
      if (res.error) throw new Error(res.error.message);
      if (!res.data) throw new Error("no answer");
      return res.data;
    },
  });

  if (isPending) return <p className={styles.health}>Checking the server…</p>;
  if (error) return <p className={styles.health}>Server unavailable: {error.message}</p>;
  return (
    <p className={styles.health}>
      Server: {data.status} (version {data.version})
    </p>
  );
}
