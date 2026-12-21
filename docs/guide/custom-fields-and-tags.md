# Custom fields and tags

The core records keep the basics: a contact's name, email and phone, a
deal's value and stage. **Custom fields** add the facts your business needs,
such as how a customer heard of you. **Tags** are quick labels, such as
`vip`.

## Custom fields

A custom field belongs to one record type (contacts, companies or deals) and
has a type:

| Type | Holds |
|---|---|
| Text | One line of text. |
| Long text | Several lines of text, shown with its line breaks. |
| Number | A plain number. |
| Currency | An amount, shown in the workspace currency, such as `$1,234.56`. Type the number, such as `1234.56`. |
| Date | A date. |
| Select | One choice from a list you set. |
| Multi-select | Any number of choices from a list you set, ticked in the form and shown as chips. |
| Checkbox | Yes or no. Unticked saves as No. |
| URL | A web address starting with `http://` or `https://`, shown as a link that opens in a new tab. |
| Email | An email address, shown as a link that starts a message. |
| Phone | A phone number, shown as a link that calls it on a phone. |

Custom fields show in the record's form and on its page under a group
heading, such as "Lead details". A field a pack added says which pack. On a
record's page, click a value to change it in place. A field marked
**required** must be filled in before the record saves.

### Managing fields

Owners manage fields under **Settings**, **Custom fields**. There is a tab
for each record type: Contacts, Companies, Deals.

- **Add a field**: give a **Label** (what people see), a **Key** (lowercase
  with underscores, such as `referral_source`), a **Type**, an optional
  **Group**, the **Select options** (one per line, for a select or a
  multi-select), and whether
  it is **Required on save**. The key and the type cannot change once the
  field exists.
- **Edit** changes the label, group, options and required setting.
- **Up** and **Down** change the order fields appear in.
- **Retire** takes a field out of forms, pages and lists. The values already
  entered stay on the records. Retired fields are listed below the active
  ones, and **Restore** brings one back.

Packs add fields the same way; see [Packs](../packs/index.md).

## Tags

Type tags in a record's form, separated by commas: `vip, wholesale`. On a
record's page, the pencil beside **Tags** changes them in place.

Tags are stored in lower case, and a leading `#` is dropped, so `#VIP` and
`vip` are the same tag. A tag can be up to 64 characters.

To see every record with a tag, click the tag on a list or a record's page,
or use the **Tag** button above a list. A "Tag is vip" chip shows the filter;
its **x** removes it.
