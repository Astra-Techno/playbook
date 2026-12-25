import 'package:flutter/material.dart';
import 'icons.dart';

class SportCategory {
  final String id;
  final String label;
  final IconData icon;
  final String emoji;

  const SportCategory({
    required this.id,
    required this.label,
    required this.icon,
    required this.emoji,
  });
}

const sportCategories = [
  SportCategory(id: 'All', label: 'All', icon: AppIcons.layers, emoji: '🏟️'),
  SportCategory(id: 'turf', label: 'Football', icon: AppIcons.flag, emoji: '⚽'),
  SportCategory(id: 'shuttle', label: 'Badminton', icon: AppIcons.wind, emoji: '🏸'),
  SportCategory(id: 'tennis', label: 'Tennis', icon: AppIcons.activity, emoji: '🎾'),
  SportCategory(id: 'cricket', label: 'Cricket', icon: AppIcons.target, emoji: '🏏'),
  SportCategory(id: 'gym', label: 'Gym', icon: AppIcons.dumbbell, emoji: '🏋️'),
  SportCategory(id: 'swimming', label: 'Swimming', icon: AppIcons.waves, emoji: '🏊'),
  SportCategory(id: 'boxing', label: 'Boxing', icon: AppIcons.swords, emoji: '🥊'),
  SportCategory(id: 'basket', label: 'Basketball', icon: AppIcons.circle, emoji: '🏀'),
];
