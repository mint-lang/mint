import { Component } from "preact";
import { Signal } from "@preact/signals";
import { compare } from "./equality";
import { Captures, Equals } from "./symbols";

// A closure the compiler makes for a function in the source (an anonymous
// function, or a wrapper it makes around one) carries what it captures: an
// id for its place in the source and the local bindings it uses from around
// it. Two of the same place with equal bindings compare equal (see
// `Function[Equals]` in equality.js), so a component which gets a new one
// each render doesn't render again for it. `tag` is the id, or an array of
// the id and the bindings.
export const capture = (tag, fn) => {
  fn[Captures] = tag;
  return fn;
};


// The object of a component's instance (see `Instance` in the compiler): it
// holds the component's functions, gets and values, and it is what closures
// made for it capture. Two objects of different instances are never equal
// (even if they hold equal values), so a closure of one instance never
// compares equal to the one of an other.
const same = function (other) {
  return this === other;
};

export const instance = (values) => {
  values[Equals] = same;
  return values;
};

// A value of a component (a property or a value provided to it) is a cell: a
// signal which only changes when it differs (`compare`), so a new function of
// the same code or a new virtual node of the same content doesn't notify
// those who read it. Those who read a cell while rendering subscribe to it.
export class Cell extends Signal {
  get value() {
    return super.value;
  }

  set value(value) {
    if (!compare(this.peek(), value)) super.value = value;
  }
}

// Makes the cells of a component (once: they are kept on its instance).
export const cells = (owner, names) => {
  for (const name in names) owner[name] ||= new Cell();
};

// A component renders again when its own state changed (`setState`, which
// hooks call and the signals' updater calls with an empty state), otherwise
// only when a property differs. Properties differ by `compare`: a new
// function of the same code and equal bindings, or a new virtual node of the
// same type, key and properties, is not a difference. (This replaces the one
// of @preact/signals, which compared properties by identity and only skipped
// components which read signals.)
//
// A pending state change is known by `setState` having been called since the
// component last rendered (the flags of the signals' integration are not
// public, and not even named the same in its distributed build).
const PENDING = Symbol("Pending");
const setState = Component.prototype.setState;

Component.prototype.setState = function (update, callback) {
  this[PENDING] = true;
  return setState.call(this, update, callback);
};

Component.prototype.shouldComponentUpdate = function (props, state) {
  if (this[PENDING]) {
    this[PENDING] = false;
    return true;
  }

  if (state && Object.keys(state).length > 0) return true;

  const old = this.props;

  for (let key in props) {
    if (key !== "__source" && !compare(props[key], old[key])) return true;
  }

  for (let key in old) {
    if (!(key in props)) return true;
  }

  return false;
};
