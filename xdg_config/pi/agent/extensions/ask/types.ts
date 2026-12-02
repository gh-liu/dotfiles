export interface QuestionInputItem {
  question: string;
  options: string[];
  multiSelect?: boolean;
}

export interface AskQuestionParams {
  questions: QuestionInputItem[];
}

export interface NormalizedQuestion {
  question: string;
  options: string[];
  multiSelect: boolean;
}

export type QuestionStatus = "unanswered" | "answered" | "skipped";

export interface QuestionAnswer {
  question: string;
  options: string[];
  multiSelect: boolean;
  status: "answered" | "skipped";
  selected: string[];
  customText?: string;
}

export interface AskQuestionDetails {
  cancelled: boolean;
  error?: string;
  answers: QuestionAnswer[];
}
