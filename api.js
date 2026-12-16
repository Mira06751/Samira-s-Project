// api.js: one place that talks to the server and turns every failure into a clear Error
export const API = location.port === '5500' ? 'http://localhost:3000/api' : '/api';

export class ApiError extends Error {
  constructor(message, status, errorId) {
    super(message);
    this.name = 'ApiError';
    this.status = status; // 0 = no answer at all
    this.errorId = errorId;
  }
}

export async function api(path, { method = 'GET', body, token } = {}) {
  const headers = {};
  if (body !== undefined) headers['Content-Type'] = 'application/json';
  if (token) headers.Authorization = `Bearer ${token}`;

  let res;
  try {
    res = await fetch(`${API}/${path}`, {
      method,
      headers,
      body: body === undefined ? undefined : JSON.stringify(body),
      signal: AbortSignal.timeout(8000), // give up after 8 seconds
    });
  } catch (err) {
    // outcome 1: NO answer
    if (err.name === 'TimeoutError') throw new ApiError('The server is too slow. Try again.', 0);
    throw new ApiError('Cannot reach the server. Check your connection.', 0);
  }

  const isJson = res.headers.get('Content-Type')?.includes('application/json');
  const data = isJson ? await res.json() : null;
  if (!res.ok) {
    // outcome 2: an error answer
    throw new ApiError(data?.error ?? `Server error (${res.status}).`, res.status, data?.errorId);
  }
  return data; // outcome 3: success
}
