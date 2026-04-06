import 'city_progress.dart';

class CountryProgress {
  final Map<String, CityProgress> cities; // stable id -> progress

  const CountryProgress({required this.cities});
}

