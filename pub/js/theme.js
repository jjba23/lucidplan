"use strict";
/* lucidplan - free and open project management for everyone
 *
 * SPDX-License-Identifier: MIT
 * Copyright © Josep Bigorra <jjbigorra@gmail.com>
 */
// The theme a reader chose, and the one control that changes it
//
// Three themes are offered rather than two: light, dark, and high contrast.
// The first two are the palette's own halves and the framework used to toggle
// between them with an icon that said neither what it was nor which one was
// showing.  High contrast is the third thing a reader can need -- a page they
// can read at a glance, with no translucency and nothing washed out -- and it
// is spelled as the dark theme plus an attribute, because that is what it is:
// the dark half of the palette with its translations removed, not a fourth set
// of colours.  `pub/css/lucidplan-luxe.css` is what reads `data-contrast` and
// loads the inks and surfaces back to full strength.
//
// Everything here is applied to `<html>` from a script written into the head,
// before the body is painted, so a page never shows one theme and then
// becomes another.  The choice is kept in the same `data-theme` key the
// framework used, so a reader who has already chosen a theme keeps it, and a
// key holding `contrast` keeps meaning what it means here.
//
// Two system settings are read, and only until the reader chooses: a system
// that asks for more contrast gets the contrast theme, and a system that asks
// for a dark interface gets the dark one.  A saved choice always wins, because
// a control that a reader used is a decision this script should not overrule
// on the next page load.
(function () {
    'use strict';
    const KEY = 'data-theme';
    const isTheme = (value) => value === 'light' || value === 'dark' || value === 'contrast';
    // What this reader has asked for, or -- before they have asked -- what their
    // system asks for.
    function preferred() {
        const saved = window.localStorage.getItem(KEY);
        if (isTheme(saved)) {
            return saved;
        }
        if (window.matchMedia('(prefers-contrast: more)').matches) {
            return 'contrast';
        }
        if (window.matchMedia('(prefers-color-scheme: dark)').matches) {
            return 'dark';
        }
        return 'light';
    }
    // High contrast travels as the dark theme plus its own attribute: the
    // palette's dark half is what is lifted, and the house stylesheet is what
    // does the lifting.
    function paint(theme) {
        const root = document.documentElement;
        root.setAttribute('data-theme', theme === 'contrast' ? 'dark' : theme);
        if (theme === 'contrast') {
            root.setAttribute('data-contrast', 'more');
        }
        else {
            root.removeAttribute('data-contrast');
        }
    }
    // The one function a page calls: the bar's theme menu, on change.
    function choose(theme) {
        const next = isTheme(theme) ? theme : 'light';
        window.localStorage.setItem(KEY, next);
        paint(next);
    }
    paint(preferred());
    // The menu says what is showing, so it is told what that is.  The listener is
    // attached here rather than written on the control as an `onchange', which
    // keeps the page from naming a function that only this script defines.  Both
    // run before the script that draws the menu around the select, because that
    // one is written at the end of the body and this one in the head: the select
    // is still the native control when its value is set here, and the drawn
    // button reads it afterwards.
    document.addEventListener('DOMContentLoaded', () => {
        const menu = document.getElementById('theme');
        if (menu instanceof HTMLSelectElement) {
            menu.value = preferred();
            menu.addEventListener('change', () => choose(menu.value));
        }
    });
})();
