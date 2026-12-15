# LiveView: a component rendered again inside a locked element's clone is deleted

A single-file reproduction for Phoenix LiveView. The view throws
`Cannot continue render due to missing component: 1` and stops updating.

Seen on phoenix_live_view 1.2.15, 1.2.16, 1.2.17 and `main` (79dd83b).

## Run

    elixir main.exs

Open http://localhost:5001, click **Hide**, then click **Bump**. The counter
stays at 0, and the browser console shows the error.

With http://localhost:5001/?lock=outside the view keeps updating. The only
difference is the element the second hook pushes from: there it is not an
ancestor of the component.

## What Hide does

A hook pushes `hide`, which removes the component. The server shows the
component again right away (a `handle_info`). When the reply to `hide` has been
applied, a second hook, on an ancestor of the component, pushes `slow`, which
the server takes 500 ms to answer. The websocket frames:

    SENT  8  event hide
    RECV  8  reply: component 1 removed
    SENT  9  cids_will_destroy [1]
    SENT 10  event slow                  pushed by the hook on the ancestor, which is locked
    RECV  -  diff: component 1 is back   the server rendered it before it handled 9
    RECV  9  ok                          the server has marked 1, after rendering it
    SENT 11  cids_destroyed [1]          component 1 is not in the document: the diff went into the ancestor's clone
    RECV 10  ok                          the lock is undone, the clone with component 1 is put in place
    RECV 11  cids: [1]                   the client prunes 1

The server handles the messages in order: it renders component 1 again while
it is not marked, 9 marks it, and 11 deletes it, because it is marked and has
not been rendered since.

After the reply to `cids_will_destroy` the client checks whether the component
is back, and sends `cids_destroyed` only when it is not. It looks in `document`
alone. The diff that brought component 1 back arrived while the ancestor was
locked (`data-phx-ref-lock`, set by the hook's `pushEvent`), so it was patched
into the lock's private clone, where the check does not look. The reply to 10
then puts component 1 into the DOM, and the reply to 11 prunes it, so the next
patch (Bump) cannot render the view.

## A component-only patch

    elixir main_component_patch.exs

The same sequence with the component inside a parent LiveComponent, so that
the diff which brings it back is a component-only diff. The steps are the
same, and the error names component 2.

On 1.2.16 the view keeps updating: a component-only patch goes to the document
although an ancestor is locked, so the client finds the component. On 1.2.17
and `main` such a patch goes into the clone of the locked ancestor too, and the
view stops as above.

Both files listen on port 5001, so run one at a time.
