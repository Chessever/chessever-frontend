#!/usr/bin/env python3
"""Stops a watch bundle that carries more than it may: any key but the public one.

  wear_bundle_check.py <aab>
Prints no key, because the log is public.
"""
import base64
import json
import re
import sys
import zipfile

PROJECT = 'oelbsuggrzyqwzmvidju'
JWT = re.compile(rb'eyJ[A-Za-z0-9_-]{10,}\.(eyJ[A-Za-z0-9_-]{10,})\.[A-Za-z0-9_-]{10,}')
SECRET = re.compile(rb'sb_secret_|sbp_[a-f0-9]{20}|service_role|-----BEGIN [A-Z ]*PRIVATE KEY|sk_live_|AIza[0-9A-Za-z_-]{35}|xox[bp]-|gh[pousr]_[A-Za-z0-9]{30}')
KEYSTORE = re.compile(r'\.(jks|keystore|p12|pfx|pem|key|properties\.bak)$|(^|/)(key\.properties|\.env)', re.I)


def main(path):
    public = 0
    with zipfile.ZipFile(path) as bundle:
        names = bundle.namelist()
        for name in names:
            if KEYSTORE.search(name):
                sys.exit(f'::error::{name} does not belong into the bundle.')
            data = bundle.read(name)
            # Android's tables may hold text with a zero after each letter.
            for text in (data, data.replace(b'\0', b'')):
                if SECRET.search(text):
                    sys.exit(f'::error::{name} looks as if it holds a secret.')
                for claims in JWT.findall(text):
                    said = json.loads(base64.urlsafe_b64decode(claims + b'=' * (-len(claims) % 4)))
                    if said.get('role') != 'anon' or said.get('ref') != PROJECT:
                        sys.exit(f'::error::{name} holds a key that is not our public one.')
            public += len(JWT.findall(data)) + len(re.findall(rb'sb_publishable_[A-Za-z0-9_-]{10,}', data))
    if not public:
        sys.exit('::error::The public key is missing, so the watch could not read anything.')
    print(f'{len(names)} files, one kind of key: the public one.')


if __name__ == '__main__':
    main(sys.argv[1])
