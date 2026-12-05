import { useQuery } from "@tanstack/react-query";
import { api } from "./api/client";

export function Health() {
  const { data, error, isPending } = useQuery({
    queryKey: ["health"],
    queryFn: async () => {
      const res = await api.GET("/api/v1/health");
      if (res.error) throw new Error(res.error.message);
      return res.data;
    },
  });

  if (isPending) return <p>Checking…</p>;
  if (error) return <p role="alert">Backend unavailable: {error.message}</p>;
  return (
    <p>
      Status: {data.status} (version {data.version})
    </p>
  );
}
