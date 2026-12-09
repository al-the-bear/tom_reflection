// What both entry points print, one `key=value` line per answer.
import 'package:link_app/link_app.dart';
import 'package:link_bottom/link_bottom.dart';
import 'package:link_left/link_left.dart';
import 'package:link_right/link_right.dart';
import 'package:tom_reflection/tom_reflection.dart';

void report() {
  for (final (type, instance) in [
    (Animal, Animal()),
    (Dog, Dog()),
    (Cat, Cat()),
    (Puppy, Puppy()),
  ]) {
    final mirror = linkReflector.reflectType(type) as ClassMirror;
    final members = mirror.instanceMembers.keys.toList()..sort();
    print('$type.members=${members.join(',')}');
    print('$type.superclass=${mirror.superclass?.simpleName}');
    print('$type.sound=${linkReflector.reflect(instance).invoke('sound', [])}');
    print('$type.name=${linkReflector.reflect(instance).invoke('name', [])}');
    print(
      '$type.sound.owner=${mirror.instanceMembers['sound']!.owner.simpleName}',
    );
  }
  print('Puppy.fetch=${linkReflector.reflect(Puppy()).invoke('fetch', [])}');
  print('Puppy.play=${linkReflector.reflect(Puppy()).invoke('play', [])}');
  final annotated =
      linkReflector.annotatedClasses.map((c) => c.simpleName).toList()..sort();
  print('annotatedClasses=${annotated.join(',')}');
}
