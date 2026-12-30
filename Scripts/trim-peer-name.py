"""Patch only the disposable glide-pairing build tree.

iPhone names may end in a space. The record validator rejects untrimmed text,
which aborts pairing with "Connection was invalidated".
"""
from pathlib import Path

model = Path('Rust/DeviceHubFFI/src/model.rs')
text = model.read_text()
field = '            display_name: peer.peer.name.clone(),\n'
tests = 'mod tests {\n    use super::*;\n'
if text.count(field) != 1 or text.count(tests) != 1:
    raise SystemExit('Unexpected peer record source')
text = text.replace(field, '            display_name: peer.peer.name.trim().to_owned(),\n')
text = text.replace(tests, tests + '''
    #[test]
    fn verified_peer_name_may_have_surrounding_spaces() {
        let peer = VerifiedPeerIdentity {
            peer: PeerDevice {
                account_id: "account".into(),
                alt_irk: vec![2; 16],
                model: "iPhone17,1".into(),
                name: "Test iphone ".into(),
                remotepairing_udid: "device".into(),
            },
            pairing_identifier: "account".into(),
            long_term_public_key: [1; 32],
        };
        assert_eq!(PeerRecord::from_verified(&peer).ok().unwrap().display_name, "Test iphone");
    }
''')
model.write_text(text)
