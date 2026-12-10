# Star data

`home_stars.csv` is adapted from the **HYG Database v4.4** by David Nash
(<https://codeberg.org/astronexus/hyg>, <https://www.astronexus.com/hyg>), which merges the
Hipparcos Catalog, the Yale Bright Star Catalog (5th edition) and the Gliese Catalog of Nearby
Stars (3rd edition).

The HYG Database is licensed under the
[Creative Commons Attribution-ShareAlike 4.0 International License](https://creativecommons.org/licenses/by-sa/4.0/).

## What was changed

`tools/build_home_stars.py` made `home_stars.csv` from `hyg_v44.csv.gz`:

- only stars within 520 light-years with a measured distance are kept, minus those the game's
  hand-entered star list already has, and minus rows no home cluster could ever draw;
- positions are converted from parsecs to light-years;
- names are built from the proper name, Bayer, Flamsteed, Gliese, HD or HIP designation;
- the spectral type is reduced to one letter, and a mass and age are estimated for each star
  (HYG has neither);
- a column gives the density at which the game draws each star, from its luminosity rank.

`home_stars.csv` is therefore an adaptation of the HYG Database and is licensed under the same
terms, CC BY-SA 4.0.
