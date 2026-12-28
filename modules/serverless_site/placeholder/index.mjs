// Placeholder until the first deploy. It also shows two things the real app
// should do: redirect to the canonical host, and keep staging out of search.
const { CANONICAL_HOST, APP_ENV } = process.env;

export async function handler(event) {
  // The warm-up schedule invokes the function without an HTTP request.
  if (!event.requestContext?.http) return { statusCode: 204 };

  const host = event.requestContext.domainName;
  if (CANONICAL_HOST && host !== CANONICAL_HOST) {
    const query = event.rawQueryString ? `?${event.rawQueryString}` : "";
    return {
      statusCode: 301,
      headers: { location: `https://${CANONICAL_HOST}${event.rawPath}${query}` },
    };
  }

  const headers = { "content-type": "text/html; charset=utf-8" };
  if (APP_ENV !== "production") headers["x-robots-tag"] = "noindex, nofollow";
  return {
    statusCode: 200,
    headers,
    body: "<!doctype html><title>Ready</title><h1>Infrastructure is ready</h1><p>Deploy your site to replace this page.</p>",
  };
}
