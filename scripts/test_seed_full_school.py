import unittest
from seed_full_school import plan, CLASSES

class SeedTests(unittest.TestCase):
    def test_allocation(self):
        rows=plan(20)
        self.assertEqual(len(rows),20)
        self.assertEqual(len(set(n for n,c in rows)),20)
        for c in CLASSES:
            self.assertEqual(sum(k==c for n,k in rows),5)
    def test_invalid_count(self):
        for count in (0,101):
            with self.assertRaises(ValueError):
                plan(count)

if __name__=="__main__":
    unittest.main()
