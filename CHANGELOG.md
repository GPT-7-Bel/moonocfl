# MoonOCFL changes

## 0.3.0

- Audit all prior manifest paths up to their version cutoffs. Report each missing, extra or reassigned location, including duplicate physical copies. Rehash every historical path during a change of primary algorithm.
- Expose version metadata, physical locations and location differences through the library. Report changed version fields in prior inventories as W011 without logging contributor details.
- Reject invalid timestamps, undeclared layout entries, duplicate JSON keys, illegal zero-padding rollover and case-mismatched state references. Mixed-case digest spelling remains valid when references match the original key. Optional user and message fields can generate warnings.
- Exercise the 80 pinned OCFL 1.1 objects. Test all versions of every readable object, refused recovery of each bad one, mixed specifications, multi-chunk data, Unicode names, restoration cleanup and an external library consumer.

## 0.2.0

Support 1.0 inventory history in 1.1 objects and verify the five standard additional digest algorithms across inventory copies. Test the official incorrect MD5 example.

## 0.1.0

Initial local object inspection, logical listing, comparison, verification and restoration.
