// Tiny UI layer: Preact + htm via import map (see index.html). No build step.
import { h, render } from 'preact';
import { useState, useEffect, useMemo, useCallback } from 'preact/hooks';
import htm from 'htm';

export const html = htm.bind(h);
export { render, useState, useEffect, useMemo, useCallback };
