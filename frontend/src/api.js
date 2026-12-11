import { InteractionRequiredAuthError } from "@azure/msal-browser";
import { apiRequest, msalInstance } from "./auth.js";

const API_URL = import.meta.env.VITE_API_URL;

async function getToken() {
  const account = msalInstance.getActiveAccount() ?? msalInstance.getAllAccounts()[0];
  try {
    const result = await msalInstance.acquireTokenSilent({ ...apiRequest, account });
    return result.accessToken;
  } catch (error) {
    if (error instanceof InteractionRequiredAuthError) {
      await msalInstance.acquireTokenRedirect(apiRequest);
    }
    throw error;
  }
}

export async function api(path, { method = "GET", body } = {}) {
  const token = await getToken();
  const response = await fetch(`${API_URL}${path}`, {
    method,
    headers: {
      Authorization: `Bearer ${token}`,
      ...(body ? { "Content-Type": "application/json" } : {}),
    },
    body: body ? JSON.stringify(body) : undefined,
  });
  if (!response.ok) {
    let message = response.statusText;
    try {
      message = (await response.json()).detail ?? message;
    } catch {
      /* non-JSON error body */
    }
    throw new Error(message);
  }
  return response.status === 204 ? null : response.json();
}