"""Checks qute-rbw's decisions about which logins it may fill.

Run by `nix flake check` (features/apps/qutebrowser/default.nix), against
the built script named in $QUTE_RBW.
"""

import importlib.machinery
import importlib.util
import os
import unittest

loader = importlib.machinery.SourceFileLoader("qute_rbw", os.environ["QUTE_RBW"])
spec = importlib.util.spec_from_loader("qute_rbw", loader)
rbw = importlib.util.module_from_spec(spec)
loader.exec_module(rbw)


def login(name, *uris):
    return {"name": name, "uris": list(uris)}


GITHUB = login("GitHub", "https://github.com/login")
BANK = login("Bank", "https://bank.example.co.uk")
ROUTER = login("Router", "192.168.1.1")
MIXED = login("Old site", "http://old.example.org", "https://old.example.org")
PAGES = login("Pages", "https://alice.github.io")
VAULT = [GITHUB, BANK, ROUTER, MIXED, PAGES]


class Matching(unittest.TestCase):
    def test_same_host_and_subdomain(self):
        self.assertEqual(rbw.match_rank("github.com", "github.com"), 0)
        self.assertEqual(rbw.match_rank("gist.github.com", "github.com"), 1)

    def test_same_base_domain(self):
        self.assertEqual(rbw.match_rank("www.bank.example.co.uk", "login.bank.example.co.uk"), 2)

    def test_public_suffix_is_not_a_shared_site(self):
        # github.io is on the public suffix list: two users' pages are
        # different sites
        self.assertIsNone(rbw.match_rank("mallory.github.io", "alice.github.io"))
        self.assertIsNone(rbw.match_rank("other.co.uk", "bank.example.co.uk"))

    def test_domains_that_share_a_login(self):
        self.assertEqual(rbw.match_rank("www.youtube.com", "accounts.google.com"), 3)
        self.assertEqual(rbw.match_rank("www.amazon.co.uk", "amazon.com"), 3)
        self.assertIsNone(rbw.match_rank("www.youtube.com", "amazon.com"))
        self.assertIsNone(rbw.match_rank("youtube.com.evil.net", "google.com"))
        self.assertIsNone(rbw.match_rank("amazon-login.co.uk", "amazon.com"))
        self.assertIsNone(rbw.match_rank("192.168.1.1", "google.com"))

    def test_lookalike_does_not_match(self):
        self.assertIsNone(rbw.match_rank("github.com.evil.net", "github.com"))
        self.assertIsNone(rbw.match_rank("bank-example.co.uk", "bank.example.co.uk"))

    def test_ip_address(self):
        self.assertEqual(rbw.match_rank("192.168.1.1", "192.168.1.1"), 0)
        self.assertIsNone(rbw.match_rank("192.168.1.2", "192.168.1.1"))
        # The same last two numbers, but another device
        self.assertIsNone(rbw.match_rank("10.0.1.1", "192.168.1.1"))
        self.assertIsNone(rbw.match_rank("192.168.1.1", "1.1"))


class Candidates(unittest.TestCase):
    def test_fill_offers_only_matches(self):
        self.assertEqual(rbw.candidates_for(VAULT, "github.com", copy=False), ([GITHUB], True))

    def test_fill_with_no_match_is_refused(self):
        with self.assertRaises(rbw.Fail):
            rbw.candidates_for(VAULT, "github.com.evil.net", copy=False)
        with self.assertRaises(rbw.Fail):
            rbw.candidates_for(VAULT, "", copy=False)

    def test_copy_with_no_match_offers_everything(self):
        self.assertEqual(rbw.candidates_for(VAULT, "github.com.evil.net", copy=True), (VAULT, False))


class Downgrade(unittest.TestCase):
    def test_https_login_on_http_page(self):
        self.assertTrue(rbw.downgrade("http://github.com/login", GITHUB))

    def test_https_page(self):
        self.assertFalse(rbw.downgrade("https://github.com/login", GITHUB))

    def test_login_saved_for_http(self):
        self.assertFalse(rbw.downgrade("http://old.example.org", MIXED))

    def test_bare_domain_allows_http(self):
        self.assertFalse(rbw.downgrade("http://192.168.1.1/", ROUTER))


if __name__ == "__main__":
    unittest.main()
