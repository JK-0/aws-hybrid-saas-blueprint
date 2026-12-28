// API Gateway authorizer: allows a request only from the addresses listed in an
// SSM parameter. The AWS SDK is part of the Lambda Node.js runtime.
import { BlockList, isIP } from "node:net";
import { GetParameterCommand, SSMClient } from "@aws-sdk/client-ssm";

const ssm = new SSMClient({});
const CACHE_MS = 60_000;
let cached = { list: null, expires: 0 };

export function parse(value) {
  const list = new BlockList();
  for (const entry of value.split(",").map((item) => item.trim()).filter(Boolean)) {
    const [address, prefix] = entry.split("/");
    const version = isIP(address);
    if (!version) {
      console.error(`Ignoring invalid entry: ${entry}`);
      continue;
    }
    const bits = prefix === undefined ? (version === 4 ? 32 : 128) : Number(prefix);
    list.addSubnet(address, bits, `ipv${version}`);
  }
  return list;
}

export function allows(list, address) {
  const version = isIP(address ?? "");
  return version !== 0 && list.check(address, `ipv${version}`);
}

async function allowlist() {
  if (Date.now() >= cached.expires) {
    const { Parameter } = await ssm.send(
      new GetParameterCommand({ Name: process.env.PARAMETER_NAME }),
    );
    cached = { list: parse(Parameter.Value), expires: Date.now() + CACHE_MS };
  }
  return cached.list;
}

// Any error makes API Gateway refuse the request, so a failure never opens the site.
export async function handler(event) {
  return { isAuthorized: allows(await allowlist(), event.requestContext?.http?.sourceIp) };
}
