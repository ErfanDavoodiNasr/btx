package com.example;

public class Main {
  public static void main(String[] args) {
    String argument = args.length == 0 ? "none" : args[0];
    System.out.println("module-b:" + Shared.message() + ":" + argument);
  }
}
