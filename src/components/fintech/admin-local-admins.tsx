import { useEffect, useState, type FormEvent } from "react";
import { Button } from "@/components/ui/button";
import { supabase } from "@/integrations/supabase/client";

type UserOption = {
  user_id: string;
  unique_id: string;
  phone: string | null;
};

type LocalAdmin = UserOption & { granted_at: string };

export function AdminLocalAdmins() {
  const [query, setQuery] = useState("");
  const [candidates, setCandidates] = useState<UserOption[]>([]);
  const [localAdmins, setLocalAdmins] = useState<LocalAdmin[]>([]);
  const [loading, setLoading] = useState(true);
  const [searching, setSearching] = useState(false);
  const [workingUser, setWorkingUser] = useState<string | null>(null);
  const [error, setError] = useState("");

  async function loadLocalAdmins() {
    setLoading(true);
    const { data, error: listError } = await supabase.rpc("admin_list_local_admins");
    if (listError) {
      setError(listError.message);
      setLocalAdmins([]);
    } else {
      setLocalAdmins(data ?? []);
      setError("");
    }
    setLoading(false);
  }

  useEffect(() => {
    void loadLocalAdmins();
  }, []);

  async function searchUsers(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const searchTerm = query.trim();
    if (searchTerm.length < 2) {
      setError("Enter at least 2 characters to search.");
      return;
    }

    setSearching(true);
    setError("");
    const { data, error: searchError } = await supabase.rpc("admin_find_local_admin_candidates", {
      _search: searchTerm,
    });
    if (searchError) {
      setError(searchError.message);
      setCandidates([]);
    } else {
      setCandidates(data ?? []);
    }
    setSearching(false);
  }

  async function addLocalAdmin(user: UserOption) {
    setWorkingUser(user.user_id);
    setError("");
    const { error: addError } = await supabase.rpc("admin_add_local_admin", {
      _user_id: user.user_id,
    });
    if (addError) {
      setError(addError.message);
    } else {
      setCandidates((current) => current.filter((candidate) => candidate.user_id !== user.user_id));
      await loadLocalAdmins();
    }
    setWorkingUser(null);
  }

  async function revokeLocalAdmin(user: LocalAdmin) {
    if (!confirm(`Remove local admin access for ${user.unique_id}?`)) return;
    setWorkingUser(user.user_id);
    setError("");
    const { error: revokeError } = await supabase.rpc("admin_revoke_local_admin", {
      _user_id: user.user_id,
    });
    if (revokeError) {
      setError(revokeError.message);
    } else {
      setLocalAdmins((current) =>
        current.filter((localAdmin) => localAdmin.user_id !== user.user_id),
      );
    }
    setWorkingUser(null);
  }

  return (
    <section className="admin-section space-y-6">
      <div>
        <h2 className="text-base font-semibold">Add a local admin</h2>
        <p className="mt-1 text-sm text-muted-foreground">
          Find an existing TataPay account by TataPay ID or mobile number. Local admins can only
          view transactions created from the time access is granted; they cannot review or change
          them. They sign in to their existing account and open /local-admin.
        </p>
      </div>

      <form onSubmit={searchUsers} className="flex flex-col gap-3 sm:flex-row">
        <input
          aria-label="Search TataPay accounts"
          className="min-w-0 flex-1 rounded-md border bg-background px-3 py-2"
          value={query}
          onChange={(event) => setQuery(event.target.value)}
          maxLength={100}
          placeholder="TataPay ID or mobile number"
        />
        <Button type="submit" disabled={searching}>
          {searching ? "Searching…" : "Find account"}
        </Button>
      </form>

      {error && (
        <p className="text-sm text-destructive" role="alert">
          {error}
        </p>
      )}

      {candidates.length > 0 && (
        <div className="admin-table-scroll">
          <table className="admin-table">
            <thead>
              <tr>
                <th>TataPay ID</th>
                <th>Mobile number</th>
                <th>Access</th>
              </tr>
            </thead>
            <tbody>
              {candidates.map((candidate) => (
                <tr key={candidate.user_id}>
                  <td>{candidate.unique_id}</td>
                  <td>{candidate.phone || "—"}</td>
                  <td>
                    <Button
                      size="sm"
                      disabled={workingUser !== null}
                      onClick={() => void addLocalAdmin(candidate)}
                    >
                      {workingUser === candidate.user_id ? "Adding…" : "Add local admin"}
                    </Button>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}

      <div>
        <h2 className="mb-3 text-base font-semibold">Current local admins</h2>
        <div className="admin-table-scroll">
          <table className="admin-table">
            <thead>
              <tr>
                <th>TataPay ID</th>
                <th>Mobile number</th>
                <th>Access started</th>
                <th>Action</th>
              </tr>
            </thead>
            <tbody>
              {loading ? (
                <tr>
                  <td colSpan={4}>Loading local admins…</td>
                </tr>
              ) : localAdmins.length === 0 ? (
                <tr>
                  <td colSpan={4}>No local admins added.</td>
                </tr>
              ) : (
                localAdmins.map((user) => (
                  <tr key={user.user_id}>
                    <td>{user.unique_id}</td>
                    <td>{user.phone || "—"}</td>
                    <td>{new Date(user.granted_at).toLocaleString("en-IN")}</td>
                    <td>
                      <Button
                        size="sm"
                        variant="destructive"
                        disabled={workingUser !== null}
                        onClick={() => void revokeLocalAdmin(user)}
                      >
                        {workingUser === user.user_id ? "Removing…" : "Remove"}
                      </Button>
                    </td>
                  </tr>
                ))
              )}
            </tbody>
          </table>
        </div>
      </div>
    </section>
  );
}
