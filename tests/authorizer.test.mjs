// Run with: node --test tests/authorizer.test.mjs   (no npm install: the AWS SDK is stubbed)
import assert from "node:assert/strict";
import { registerHooks } from "node:module";
import { test } from "node:test";

registerHooks({
  resolve: (specifier, context, next) =>
    specifier === "@aws-sdk/client-ssm"
      ? {
          url: "data:text/javascript,export class SSMClient{send(){return{Parameter:{Value:'203.0.113.7'}}}};export class GetParameterCommand{}",
          shortCircuit: true,
        }
      : next(specifier, context),
});

const { allows, handler, parse } = await import("../modules/ip_allowlist/src/index.mjs");
const site = await import("../modules/serverless_site/placeholder/index.mjs");

test("matches single addresses and ranges, IPv4 and IPv6", () => {
  const list = parse("203.0.113.7, 198.51.100.0/24,2001:db8:1::/64");
  for (const ip of ["203.0.113.7", "198.51.100.200", "2001:db8:1::abcd"]) assert.ok(allows(list, ip), ip);
  for (const ip of ["203.0.113.8", "198.51.101.1", "2001:db8:2::1", "", undefined, "junk"]) {
    assert.equal(allows(list, ip), false, String(ip));
  }
});

test("ignores invalid entries instead of opening the site", () => {
  assert.equal(allows(parse("anything,,"), "203.0.113.7"), false);
});

test("handler reads the source address from the request", async () => {
  const event = (sourceIp) => ({ requestContext: { http: { sourceIp } } });
  assert.deepEqual(await handler(event("203.0.113.7")), { isAuthorized: true });
  assert.deepEqual(await handler(event("203.0.113.8")), { isAuthorized: false });
  assert.deepEqual(await handler({}), { isAuthorized: false });
});

test("placeholder page answers requests and warm-ups", async () => {
  assert.equal((await site.handler({ source: "warm-up" })).statusCode, 204);
  const page = await site.handler({ rawPath: "/", requestContext: { http: {}, domainName: "x" } });
  assert.equal(page.statusCode, 200);
  assert.equal(page.headers["x-robots-tag"], "noindex, nofollow");
});
