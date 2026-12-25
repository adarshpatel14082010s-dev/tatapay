import { useEffect, useState, type FormEvent } from "react";
import { Button } from "@/components/ui/button";
import { supabase } from "@/integrations/supabase/client";

const pageSize = 20;

export function AdminUsers() {
  const [query, setQuery] = useState("");
  const [search, setSearch] = useState("");
  const [offset, setOffset] = useState(0);
  const [revision, setRevision] = useState(0);
  const [users, setUsers] = useState<
    {
      user_id: string;
      unique_id: string;
      phone: string | null;
      created_at: string;
      available_balance: number;
    }[]
  >([]);
  const [hasNext, setHasNext] = useState(false);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState("");

  useEffect(() => {
    let active = true;

    async function loadUsers() {
      setLoading(true);
      setError("");
      try {
        const { data, error: queryError } = await supabase.rpc("admin_list_users", {
          _search: search,
          _limit: pageSize + 1,
          _offset: offset,
        });
        if (queryError) throw queryError;
        if (!data) throw new Error("The user list returned no data.");
        if (active) {
          setUsers(data.slice(0, pageSize));
          setHasNext(data.length > pageSize);
        }
      } catch (cause) {
        if (active) {
          setUsers([]);
          setHasNext(false);
          setError(cause instanceof Error ? cause.message : "Could not load users.");
        }
      } finally {
        if (active) setLoading(false);
      }
    }

    void loadUsers();
    return () => {
      active = false;
    };
  }, [offset, revision, search]);

  function submitSearch(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setOffset(0);
    setSearch(query.trim());
    setRevision((value) => value + 1);
  }

  return (
    <section className="admin-section space-y-4">
      <div>
        <h2 className="text-base font-semibold">User list</h2>
        <p className="mt-1 text-sm text-muted-foreground">
          Search by TataPay ID or mobile number. Available balance excludes pending withdrawals.
        </p>
      </div>
      <form onSubmit={submitSearch} className="flex flex-col gap-3 sm:flex-row">
        <input
          aria-label="Search users by TataPay ID or mobile number"
          className="min-w-0 flex-1 rounded-md border bg-background px-3 py-2"
          value={query}
          onChange={(event) => setQuery(event.target.value)}
          maxLength={100}
          placeholder="TataPay ID or mobile number"
        />
        <Button type="submit" disabled={loading}>
          Search
        </Button>
      </form>

      {error && (
        <p className="text-sm text-destructive" role="alert">
          {error}
        </p>
      )}
      <div className="admin-table-scroll">
        <table className="admin-table">
          <thead>
            <tr>
              <th>TataPay ID</th>
              <th>Mobile number</th>
              <th>Available balance</th>
              <th>Joined</th>
            </tr>
          </thead>
          <tbody>
            {loading ? (
              <tr>
                <td colSpan={4}>Loading users…</td>
              </tr>
            ) : error ? (
              <tr>
                <td colSpan={4}>User records are unavailable.</td>
              </tr>
            ) : users.length === 0 ? (
              <tr>
                <td colSpan={4}>No matching users.</td>
              </tr>
            ) : (
              users.map((user) => (
                <tr key={user.user_id}>
                  <td>{user.unique_id}</td>
                  <td>{user.phone || "—"}</td>
                  <td>
                    ₹
                    {Number(user.available_balance).toLocaleString("en-IN", {
                      minimumFractionDigits: 2,
                      maximumFractionDigits: 2,
                    })}
                  </td>
                  <td>{new Date(user.created_at).toLocaleDateString("en-IN")}</td>
                </tr>
              ))
            )}
          </tbody>
        </table>
      </div>
      <div className="flex items-center justify-between">
        <Button
          variant="outline"
          disabled={loading || offset === 0}
          onClick={() => setOffset((value) => Math.max(0, value - pageSize))}
        >
          Previous
        </Button>
        <span className="text-xs text-muted-foreground">Page {offset / pageSize + 1}</span>
        <Button
          variant="outline"
          disabled={loading || !hasNext}
          onClick={() => setOffset((value) => value + pageSize)}
        >
          Next
        </Button>
      </div>
    </section>
  );
}
