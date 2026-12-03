/* lucidplan - free and open project management for everyone
 *
 * SPDX-License-Identifier: MIT
 * Copyright © Josep Bigorra <jjbigorra@gmail.com>
*/

// The search box the backlog and the list of projects open with.
//
// The narrowing a page is being read under is already its query string -- a
// saved filter is exactly that string -- so a search is the same page with one
// parameter replaced rather than a second request the server has to know
// about.  Everything else in the query string travels unchanged, which is what
// keeps a search inside the filter that is already on.
//
// The field is a plain form first: with nothing typed the browser submits it
// the ordinary way, so a reader who presses Enter on an untouched box gets the
// page they were on rather than a query string saying nothing.

"use strict";

/**
 * Send the reader to the current page narrowed by what the box holds.
 *
 * The form's own submit is what calls this, and its answer is what the browser
 * reads: #f means the navigation has already been started here.
 */
function addSearchQueryParam(_form: HTMLFormElement): boolean {
  const field = document.querySelector<HTMLInputElement>('input[name="search"]');
  const search = field ? field.value : '';

  if (!search) {
    return true; // Nothing typed: let the form submit as it is.
  }

  // `URLSearchParams' both reads and writes the encoding, so a value holding an
  // `&' or an accent is one parameter rather than two, and a parameter already
  // in the address keeps its own encoding instead of being re-encoded.
  const params = new URLSearchParams(window.location.search);
  params.set('search', search);

  window.location.assign(`${window.location.pathname}?${params.toString()}`);
  return false;
}
