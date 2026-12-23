# corpus

Bytes that `spatial_fabric_codec_test` reads. Nothing here is fetched when a gate runs.

## Copied byte for byte from the stock engine

From `MetaversalCorp/Sneeze` at `d54bba67b6aa87d7399154870342c80c3e68115e`, Apache-2.0
(Copyright Metaversal Corporation):

| File | Upstream path | SHA-256 |
|---|---|---|
| `sample.msf` | `tools/MsfViewer/sample.msf` | `d721ea72cc7c30219419506705b2aa722509703d218c4b893dd6048aa133b46d` |
| `provider-cert.pem` | `tests/certs/provider-cert.pem` | `dc48c2375e1a4225a01746a43da7e538fafed597b204bdf223c11252aae72306` |
| `ca-cert.pem` | `tests/certs/ca-cert.pem` | `4c6256747b869c86ed0c8f2b19023bf0010d3f7a2f7e9bd11471357ae8bc4d09` |

`sample.msf` is a file the stock signing tool wrote: RS256, the test provider's certificate as the leaf.
Its payload is the engine's old demonstration document, not a fabric, and is kept because the bytes are
what the signature covers. Both certificates are valid from 2026-04-17 to 2027-04-17, so the test judges
the chain at a fixed time inside that year and again at one after it.

The matching private keys are upstream beside the certificates and are not copied: the test makes its own
keys for the signing checks.

The leaf's fingerprint the test expects,
`482cda4c2b6c2a81f46a39ec4232f140b24b439dba4b6040b4b7610506c490b7`, was computed outside this code:

    openssl x509 -in provider-cert.pem -pubkey -noout | openssl pkey -pubin -outform DER | sha256sum

## Written here

`stool.json` and `stool-and-bucket.json` follow the two examples of the public guides
(https://omb.wiki/guides/fabrics-quickstart and https://omb.wiki/guides/fabric-json, content in the public
domain). The first is the guide's file as printed. The second is written from the guide's description of
its second example, since the guide shows that file only through an interactive viewer.

## Fetched, not carried

A stock deployment's own files, which the flake fetches at pinned hashes into
`share/spatial_fabric/stock/` of `.#spatial_fabric_tools` (see `stockArtemisFabric` and `stockMapModule`
in `flake.nix`). They carry no licence notice, so they are read as test input and not copied here.

| File | Address | SHA-256 |
|---|---|---|
| `artemis.msf.json` | `https://cdn.rp1.com/fabric/artemis.msf.json` | `92b614afabf6e1cf79e6570f9f3f1a25609d3fa37099927733b4238011d9f5f0` |
| `map.wasm` | `https://cdn.rp1.com/fabric/wasm/map.wasm` | `a7b9b03a6bf7e88a3cd3dd65fff6dae263f7c8ad61864dbd6aedcadfbcf66718` |

What they settled:

- A module pin is the lowercase hex SHA-256 of the module: the fabric's `sHash` is the digest of the
  `map.wasm` beside it.
- A fabric file is not held to the map database's rules. This scene puts comets of type 14 under comet
  systems of type 135, which `call_RMCObject_Validate_Type` would refuse (a child's type may not be below
  its parent's). `map_rules_differential` pins that count at three pairs of forty-eight.
- A node's `Resource.sReference` may name another fabric (`earth-system.msf.json`), not only a model.
