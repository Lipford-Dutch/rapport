# Photos, logos and files

A contact can have a photo, a company a logo, and contacts, companies and
deals can each keep files: a quote, a signed agreement, photos of a job.

## A photo or a logo

Without one, a contact shows the first letters of the name in a circle and a
company shows them in a rounded square. Punctuation is skipped, so
"Alder & Pine Studio" shows **AP**.

To add or change one:

- On the contact's or company's page, click the picture beside the name and
  choose **Upload photo** (or **Upload logo**). The image is saved as soon as
  you pick it. **Remove photo** takes it away.
- Or, on the **Edit** form, click **Choose image** under **Photo** (or
  **Logo**). The new picture shows straight away, and is saved with the form.
  Tick **Remove image** to take the current one away.

Pictures can be PNG, JPG or WebP, up to 5 MB. SVG images are refused,
because an SVG file can carry a script. A photo is cropped to fill its
circle; a logo is fitted whole onto a light tile, so a dark logo stays clear
in the dark theme.

## Files

The **Files** section of a contact, company or deal lists its files, newest
first, with each one's size and the day it was added.

- To add files, click the file box under the list, pick one or more files
  (up to 20 at a time, 25 MB each) and click **Upload**.
- **Download** saves a copy. Files are always downloaded, never opened in the
  browser tab, so a web page or image someone uploads cannot run inside
  rapport.
- The bin button removes a file, after you confirm. A removed file cannot be
  brought back except from a backup.

Keep business documents here only. Never upload credit applications, Social
Security numbers or scans of ID cards.

## Where they are kept

Pictures and files live in the uploads folder under the data folder
(`RAPPORT_DATA`, `storage/` by default), and `bin/rapport backup` includes
them; see [Backup and restore](../getting-started/backup.md). They are only
served to people who are signed in.
