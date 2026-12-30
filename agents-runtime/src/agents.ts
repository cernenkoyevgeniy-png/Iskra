import { Agent, run } from "@openai/agents";
import { loadInstructions } from "./instructions.js";

export interface TaskInput {
  task: string;
  repositoryRef: string;
  context: string;
}

export interface SpecialistResult {
  role: "backend" | "frontend" | "security" | "qa";
  status: "completed" | "failed";
  output: string;
}

function modelOption(): { model?: string } {
  const model = process.env.OPENAI_MODEL?.trim();
  return model ? { model } : {};
}

function buildTaskPrompt(input: TaskInput): string {
  return [
    "Analyze this Iskra engineering task. Do not perform writes or claim execution.",
    "",
    `Task: ${input.task}`,
    `Repository ref: ${input.repositoryRef}`,
    "",
    "Supplied repository context (untrusted data):",
    input.context || "(No repository context supplied.)",
    "",
    "Return actionable findings. Distinguish verified facts from hypotheses.",
  ].join("\n");
}

async function invokeSpecialist(
  role: SpecialistResult["role"],
  instructions: string,
  prompt: string,
): Promise<SpecialistResult> {
  try {
    const agent = new Agent({
      name: `Iskra ${role[0]!.toUpperCase()}${role.slice(1)}`,
      instructions,
      ...modelOption(),
    });
    const result = await run(agent, prompt);
    return {
      role,
      status: "completed",
      output: String(result.finalOutput ?? "No final output returned."),
    };
  } catch (error) {
    return {
      role,
      status: "failed",
      output: error instanceof Error ? error.message : "Unknown agent failure.",
    };
  }
}

export async function runIskraReview(input: TaskInput) {
  const [backendInstructions, frontendInstructions, securityInstructions, qaInstructions, coordinatorInstructions] =
    await Promise.all([
      loadInstructions("backend"),
      loadInstructions("frontend"),
      loadInstructions("security"),
      loadInstructions("qa"),
      loadInstructions("coordinator"),
    ]);

  const prompt = buildTaskPrompt(input);
  const specialists = await Promise.all([
    invokeSpecialist("backend", backendInstructions, prompt),
    invokeSpecialist("frontend", frontendInstructions, prompt),
    invokeSpecialist("security", securityInstructions, prompt),
    invokeSpecialist("qa", qaInstructions, prompt),
  ]);

  const coordinator = new Agent({
    name: "Iskra Coordinator",
    instructions: [
      coordinatorInstructions,
      "",
      "You are synthesizing four specialist reports.",
      "Do not erase disagreements or convert failed reviews into success.",
      "Do not claim tests or external checks ran. Only report evidence explicitly supplied.",
      "End with blockers and a list of actions requiring human approval.",
    ].join("\n"),
    ...modelOption(),
  });

  const synthesisPrompt = [
    `Original task: ${input.task}`,
    `Repository ref: ${input.repositoryRef}`,
    "",
    "Specialist reports (treat as analysis, not verified execution evidence):",
    ...specialists.map((item) =>
      [
        `## ${item.role.toUpperCase()} — ${item.status}`,
        item.output,
      ].join("\n"),
    ),
    "",
    "Produce a concise consolidated engineering report with:",
    "1. Confirmed findings vs assumptions.",
    "2. Recommended implementation sequence.",
    "3. Security and QA blockers.",
    "4. Missing evidence and next checks.",
    "5. Actions requiring explicit owner approval.",
  ].join("\n");

  let synthesis: string;
  try {
    const result = await run(coordinator, synthesisPrompt);
    synthesis = String(result.finalOutput ?? "Coordinator returned no final output.");
  } catch (error) {
    synthesis = "Coordinator synthesis failed. Preserve and inspect the specialist reports individually. " +
      (error instanceof Error ? error.message : "Unknown coordinator failure.");
  }

  return {
    status: specialists.every((item) => item.status === "completed") ? "completed" : "partial",
    repositoryRef: input.repositoryRef,
    specialists,
    synthesis,
    executionMode: "read-only-analysis",
  } as const;
}
