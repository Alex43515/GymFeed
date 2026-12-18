import {
  assert,
  assertEquals,
  assertRejects,
  assertStringIncludes,
  assertThrows,
} from "jsr:@std/assert@1";
import {
  type AiCall,
  decodeJsonObject,
  generatePlan,
  mealRecipeKey,
  minimumWorkoutsPerWeek,
  normalizeSet,
  openAiRequestBody,
  workoutMessages,
  uniqueExerciseNames,
  profileFromPrivateRow,
  sanitizeMealText,
  StarterPlanAllergyError,
  StarterPlanFormatError,
  type StarterPlanProfile,
} from "./plan.ts";

function profile(overrides: Partial<StarterPlanProfile> = {}): StarterPlanProfile {
  return {
    age: 29,
    heightCm: 180,
    weightKg: 82,
    gender: "male",
    goal: "muscle gain",
    workoutLevel: "intermediate",
    workoutsPerWeek: "3-4",
    workoutLength: "60 minutes",
    workoutPeriod: "evening",
    workoutWhere: "gym",
    mealsPerDay: "3-4",
    snacksPerDay: 1,
    foodAllergies: "none",
    weightUnit: "kg",
    ...overrides,
  };
}

function workoutJson(perWeek: number): string {
  const workouts = [];
  for (let week = 0; week < 4; week++) {
    for (let i = 0; i < perWeek; i++) {
      workouts.push({
        day_index: week * 7 + i * 2,
        name: "Full body",
        category: "Strength",
        estimated_minutes: 50,
        exercises: [
          { name: "Squat", sets: [{ weight_kg: 40, reps: 8 }, { weight_kg: "45", reps: "8" }] },
          { name: "Plank", sets: [{ duration_seconds: 45 }] },
        ],
      });
    }
  }
  return JSON.stringify({ workouts });
}

function mealJson(description = "Oats, yogurt, berries."): string {
  const meals = [];
  for (let day = 0; day < 28; day++) {
    for (const type of ["Breakfast", "Lunch", "Dinner"]) {
      meals.push({
        day_index: day,
        meal_type: type,
        name: `${type} bowl`,
        description,
        calories: 600,
        protein_g: 40,
        carbs_g: 60,
        fat_g: 20,
      });
    }
  }
  return JSON.stringify({
    nutrition_goals: { calories: 2400, protein_g: 170, carbs_g: 260, fat_g: 75 },
    meals,
  });
}

/** Answers the workout prompt and the meal prompt by inspecting the prompt;
 * recipe and guide prompts get a valid answer for every listed item. */
function fakeAi(workout: string, meal: string, recipeSteps = ["Simmer the rice for 15 minutes."]): AiCall {
  return (messages) => {
    const prompt = messages[messages.length - 1].content;
    if (prompt.includes("Write one recipe for every planned meal")) {
      const list = JSON.parse(prompt.split("\n")[1]) as { id: number }[];
      return Promise.resolve(JSON.stringify({
        recipes: list.map((m) => ({
          id: m.id,
          minutes: 20,
          ingredients: ["80 g rice", "1 tsp olive oil"],
          steps: recipeSteps,
        })),
      }));
    }
    if (prompt.includes("Write a guide for every exercise")) {
      const names = JSON.parse(prompt.split("\n")[1]) as string[];
      return Promise.resolve(JSON.stringify({
        guides: names.map((name) => ({
          name,
          muscles: ["Legs"],
          steps: ["1. Stand tall.", "Bend and return."],
          mistakes: ["Rushing."],
        })),
      }));
    }
    return Promise.resolve(prompt.includes("28-day workout plan") ? workout : meal);
  };
}

const unusedRepair: AiCall = () => Promise.reject(new Error("repair not expected"));

Deno.test("workout frequency ranges use their lower weekly value", () => {
  assertEquals(minimumWorkoutsPerWeek(profile({ workoutsPerWeek: "1" })), 1);
  assertEquals(minimumWorkoutsPerWeek(profile({ workoutsPerWeek: "3-4" })), 3);
  assertEquals(minimumWorkoutsPerWeek(profile({ workoutsPerWeek: "5+" })), 5);
  assertEquals(minimumWorkoutsPerWeek(profile({ workoutsPerWeek: "often" })), 3);
});

Deno.test("allergy safety removes negated labels and rejects ingredients", () => {
  const safe = sanitizeMealText("Mixed nuts and dried fruit, no peanuts included.", "Peanuts");
  assert(!safe.toLowerCase().includes("peanut"));
  assertStringIncludes(safe, "Mixed nuts and dried fruit");
  assertThrows(
    () => sanitizeMealText("Whole-grain toast with peanut butter.", "Peanuts"),
    StarterPlanAllergyError,
  );
  assertEquals(sanitizeMealText("Rice bowl , with  greens .", "none"), "Rice bowl, with greens.");
});

Deno.test("private profile row becomes the prompt profile", () => {
  const p = profileFromPrivateRow(
    {
      age2: "2000-01-01",
      height_cm: 178,
      weight_kg: 100,
      gender2: "Male",
      goals: "Gain Muscle, Lose weight",
      workouts: "2-3",
      workout_where: "",
      snacks: 0,
      food_alergies: "none",
    },
    "lb",
    new Date("2026-12-18T12:00:00Z"),
  );
  assertEquals(p.age, 26);
  assertEquals(p.weightUnit, "lb");
  assertEquals(p.workoutWhere, "gym or home");
  assertEquals(minimumWorkoutsPerWeek(p), 2);
});

Deno.test("JSON decoding accepts fences, double encoding and root arrays", () => {
  assertEquals(decodeJsonObject('```json\n{"workouts":[]}\n```', "workouts"), { workouts: [] });
  assertEquals(decodeJsonObject(JSON.stringify('{"meals":[1]}'), "meals"), { meals: [1] });
  assertEquals(decodeJsonObject("[1,2]", "meals"), { meals: [1, 2] });
  assertThrows(() => decodeJsonObject("42", "meals"), StarterPlanFormatError);
});

Deno.test("a complete plan is normalized to the app's shape", async () => {
  const plan = await generatePlan(profile(), fakeAi(workoutJson(3), mealJson()), unusedRepair);
  const workouts = plan.normalized["workouts"] as Record<string, unknown>[];
  const meals = plan.normalized["meals"] as Record<string, unknown>[];
  assertEquals(workouts.length, 12);
  assertEquals(meals.length, 84);
  assertEquals(workouts[0]["id"], "starter-workout-0-0");
  assertEquals((workouts[0]["exercises"] as { sets: unknown[] }[])[0].sets[1], {
    weight_kg: 45,
    reps: 8,
  });
  assertEquals(plan.normalized["nutrition_goals"], {
    calories: 2400,
    protein_g: 170,
    carbs_g: 260,
    fat_g: 75,
  });
  assertEquals(plan.normalized["version"], 1);
});

Deno.test("too few weekly workouts is rejected", async () => {
  await assertRejects(
    () => generatePlan(profile({ workoutsPerWeek: "4" }), fakeAi(workoutJson(3), mealJson()), unusedRepair),
    StarterPlanFormatError,
    "weekly frequency",
  );
});

Deno.test("an incomplete month of meals is rejected", async () => {
  const short = JSON.parse(mealJson());
  short.meals = short.meals.filter((m: { day_index: number }) => m.day_index < 27);
  await assertRejects(
    () => generatePlan(profile(), fakeAi(workoutJson(3), JSON.stringify(short)), unusedRepair),
    StarterPlanFormatError,
    "full four weeks",
  );
});

Deno.test("an allergen in meals triggers the Gemini repair and is re-checked", async () => {
  let repairCalls = 0;
  const repair: AiCall = (messages) => {
    repairCalls++;
    assertStringIncludes(messages[messages.length - 1].content, '"peanuts"');
    return Promise.resolve(mealJson("Rice, chicken, greens."));
  };
  const plan = await generatePlan(
    profile({ foodAllergies: "peanuts" }),
    fakeAi(workoutJson(3), mealJson("Toast with peanut butter.")),
    repair,
  );
  assertEquals(repairCalls, 1);
  assert(!JSON.stringify(plan.normalized).toLowerCase().includes("peanut"));

  await assertRejects(
    () =>
      generatePlan(
        profile({ foodAllergies: "peanuts" }),
        fakeAi(workoutJson(3), mealJson("Toast with peanut butter.")),
        () => Promise.resolve(mealJson("Still peanut butter.")),
      ),
    StarterPlanAllergyError,
  );
});

Deno.test("an empty provider answer is rejected", async () => {
  await assertRejects(
    () => generatePlan(profile(), fakeAi(workoutJson(3), "  "), unusedRepair),
    StarterPlanFormatError,
    "empty",
  );
});

Deno.test("recipes and exercise guides are saved with the plan", async () => {
  const plan = await generatePlan(profile(), fakeAi(workoutJson(3), mealJson()), unusedRepair);
  const recipes = plan.normalized["meal_recipes"] as Record<string, { steps: string[] }>;
  // Three dishes repeat all month at the same calories: one recipe each.
  assertEquals(Object.keys(recipes).sort(), [
    mealRecipeKey("Breakfast bowl", 600),
    mealRecipeKey("Dinner bowl", 600),
    mealRecipeKey("Lunch bowl", 600),
  ].sort());
  const guides = plan.normalized["exercise_guides"] as Record<string, { steps: string[] }>;
  assertEquals(Object.keys(guides).sort(), ["plank", "squat"]);
  assertEquals(guides["squat"].steps, ["Stand tall.", "Bend and return."]);
});

Deno.test("a recipe that names an allergen is left out, not the plan", async () => {
  const plan = await generatePlan(
    profile({ foodAllergies: "peanuts" }),
    fakeAi(workoutJson(3), mealJson(), ["Spread peanut butter on toast."]),
    unusedRepair,
  );
  assertEquals(plan.normalized["meal_recipes"], undefined);
  assertEquals((plan.normalized["meals"] as unknown[]).length, 84);
});

Deno.test("failing recipe and guide calls still save the plan", async () => {
  const base = fakeAi(workoutJson(3), mealJson());
  const flaky: AiCall = (messages, options) => {
    const prompt = messages[messages.length - 1].content;
    if (prompt.includes("Write one recipe") || prompt.includes("Write a guide")) {
      return Promise.reject(new Error("provider down"));
    }
    return base(messages, options);
  };
  const plan = await generatePlan(profile(), flaky, unusedRepair);
  assertEquals(plan.normalized["meal_recipes"], undefined);
  assertEquals(plan.normalized["exercise_guides"], undefined);
});

Deno.test("exercise names keep their first spelling", () => {
  assertEquals(uniqueExerciseNames(["Bench Press", "squat", "bench  press", " "]), [
    "squat",
    "Bench Press",
  ]);
});

Deno.test("OpenAI request matches the app for each model family", () => {
  const msgs = [{ role: "user", content: "hi" }];
  assertEquals(openAiRequestBody("gpt-6-luna", msgs, 30000, 0.35), {
    model: "gpt-6-luna",
    store: false,
    messages: msgs,
    max_completion_tokens: 16000,
    reasoning_effort: "none",
    response_format: { type: "json_object" },
  });
  assertEquals(openAiRequestBody("gpt-6.2-sol", msgs, 900, 0.2)["reasoning_effort"], "low");
  assertEquals(openAiRequestBody("gpt-4o-mini", msgs, 900, 0.2), {
    model: "gpt-4o-mini",
    store: false,
    messages: msgs,
    max_tokens: 900,
    temperature: 0.2,
    response_format: { type: "json_object" },
  });
});

Deno.test("pound loads are stored in kg like the app does", () => {
  const stored = normalizeSet({ weight_lb: 45, reps: 8 });
  assert(Math.abs((stored.weight_kg as number) - 20.4117) < 0.0001);
  assertEquals(stored.reps, 8);
  assertEquals(normalizeSet({ weight_kg: 20, reps: 10 }), { weight_kg: 20, reps: 10 });
  assertEquals(normalizeSet({ duration_seconds: 60, weight_lb: 10 }), { duration_seconds: 60 });
  assertEquals(normalizeSet({ reps: 12 }), { weight_kg: 0, reps: 12 });
});

Deno.test("the workout prompt asks for loads in the athlete's unit", () => {
  const lb = workoutMessages(profile({ weightUnit: "lb" }))[1].content;
  assertStringIncludes(lb, '{"weight_lb":45,"reps":10}');
  assertStringIncludes(lb, "preferred training unit is lb");
  const kg = workoutMessages(profile({ weightUnit: "kg" }))[1].content;
  assertStringIncludes(kg, '{"weight_kg":20,"reps":10}');
  assert(!kg.includes("weight_lb"));
});

Deno.test("a pound plan is saved in kg", async () => {
  const lbWorkout = workoutJson(3).replaceAll('"weight_kg":40', '"weight_lb":90')
    .replaceAll('"weight_kg":"45"', '"weight_lb":"100"');
  const plan = await generatePlan(profile({ weightUnit: "lb" }), fakeAi(lbWorkout, mealJson()), unusedRepair);
  const sets = ((plan.normalized["workouts"] as Record<string, unknown>[])[0]["exercises"] as { sets: Record<string, number>[] }[])[0].sets;
  assert(Math.abs(sets[0].weight_kg - 40.823) < 0.001);
  assert(Math.abs(sets[1].weight_kg - 45.359) < 0.001);
});
