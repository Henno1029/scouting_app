import 'package:flutter/material.dart';

import '../models/event_group.dart';
import '../services/weather_service.dart';
import '../theme/app_theme.dart';

/// The forecast for an outdoor event, with warnings for leaders. Only the
/// event's location is sent to Open-Meteo.
class EventWeatherCard extends StatefulWidget {
  const EventWeatherCard({
    super.key,
    required this.group,
    required this.canEdit,
  });

  final EventGroup group;
  final bool canEdit;

  @override
  State<EventWeatherCard> createState() => _EventWeatherCardState();
}

class _EventWeatherCardState extends State<EventWeatherCard> {
  EventWeather? _weather;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final weather = await WeatherService.forEvent(widget.group);
    if (mounted) setState(() => _weather = weather);
  }

  Future<void> _changePlace() async {
    final controller = TextEditingController(
      text:
          await WeatherService.placeFor(widget.group.id) ??
          widget.group.first.location,
    );
    if (!mounted) return;
    final place = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Where is the forecast for?'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Nearest town and state',
            hintText: 'e.g. Three Rivers, CA',
            helperText: 'Or latitude, longitude like 36.4, -118.9',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, ''),
            child: const Text('Use the event location'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (place == null) return;
    await WeatherService.setPlace(widget.group.id, place);
    WeatherService.clearCache();
    setState(() => _weather = null);
    await _load();
  }

  IconData _icon(DayForecast day) {
    if (day.storms) return Icons.thunderstorm_outlined;
    if (day.snow) return Icons.ac_unit;
    if (day.code >= 51) return Icons.water_drop_outlined;
    if (day.code >= 45) return Icons.foggy;
    if (day.code >= 2) return Icons.cloud_outlined;
    return Icons.wb_sunny_outlined;
  }

  static const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  @override
  Widget build(BuildContext context) {
    final weather = _weather;
    // Nothing to show for past events, or ones without a place to forecast.
    if (weather != null &&
        (weather.status == WeatherStatus.past ||
            (weather.status == WeatherStatus.noPlace && !widget.canEdit))) {
      return const SizedBox.shrink();
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.wb_cloudy_outlined,
                  color: AppTheme.scoutingBlue,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    weather?.place == null
                        ? 'Weather'
                        : 'Weather near ${weather!.place!.name}',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: AppTheme.scoutingBlue,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                if (widget.canEdit)
                  IconButton(
                    tooltip: 'Change the forecast place',
                    icon: const Icon(Icons.edit_location_alt_outlined),
                    onPressed: _changePlace,
                  ),
              ],
            ),
            const SizedBox(height: 6),
            if (weather == null)
              const LinearProgressIndicator()
            else
              ..._body(weather),
          ],
        ),
      ),
    );
  }

  List<Widget> _body(EventWeather weather) {
    Widget note(String text) =>
        Text(text, style: const TextStyle(color: AppTheme.scoutingWarmGray));
    switch (weather.status) {
      case WeatherStatus.tooFar:
        return [
          note(
            'The forecast shows up ${WeatherService.daysAhead} days before '
            'the event.',
          ),
        ];
      case WeatherStatus.noPlace:
        return [note('Add a location to the event, or set a forecast place.')];
      case WeatherStatus.notFound:
        return [
          note(
            "Couldn't find \"${weather.searched}\". Tap the pin to type the "
            'nearest town and state.',
          ),
        ];
      case WeatherStatus.offline:
        return [note("Couldn't get the forecast. Check the internet.")];
      case WeatherStatus.past:
      case WeatherStatus.ready:
        break;
    }
    return [
      for (final day in weather.days)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            children: [
              SizedBox(
                width: 78,
                child: Text(
                  '${_weekdays[day.date.weekday - 1]} '
                  '${day.date.month}/${day.date.day}',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              Icon(_icon(day), size: 20, color: AppTheme.scoutingBlue),
              const SizedBox(width: 6),
              Expanded(child: Text(day.summary)),
              Text('${day.high.round()}° / ${day.low.round()}°'),
              const SizedBox(width: 12),
              SizedBox(
                width: 44,
                child: Text(
                  '${day.rainChance}%',
                  textAlign: TextAlign.end,
                  style: const TextStyle(color: AppTheme.scoutingWarmGray),
                ),
              ),
              SizedBox(
                width: 64,
                child: Text(
                  '${day.wind.round()} mph',
                  textAlign: TextAlign.end,
                  style: const TextStyle(color: AppTheme.scoutingWarmGray),
                ),
              ),
            ],
          ),
        ),
      for (final warning in weather.warnings)
        Container(
          margin: const EdgeInsets.only(top: 6),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: warning.serious
                ? AppTheme.scoutingRed.withValues(alpha: 0.08)
                : AppTheme.scoutingLightTan,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                warning.serious ? Icons.warning_amber : Icons.info_outline,
                size: 18,
                color: warning.serious
                    ? AppTheme.scoutingRed
                    : AppTheme.scoutingBlue,
              ),
              const SizedBox(width: 6),
              Expanded(child: Text(warning.text)),
            ],
          ),
        ),
      const SizedBox(height: 6),
      const Text(
        'High / low, chance of rain, wind. Forecast from Open-Meteo.com.',
        style: TextStyle(fontSize: 11, color: AppTheme.scoutingWarmGray),
      ),
    ];
  }
}
